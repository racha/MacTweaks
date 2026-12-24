import ApplicationServices
import MacTweaksCore

/// Sees modifier changes and left clicks before apps do, and pointer moves while the pad may have to hold them back. Main thread only.
final class EventTap {
	/// Marks events MacTweaks posts itself, in `eventSourceUserData`.
	static let ownEventTag: Int64 = 0x4850_4144

	private static let keyCheckInterval = 0.5
	private static let maxEventAge = 1.0
	private static let secondsPerTick: Double = {
		var info = mach_timebase_info()
		mach_timebase_info(&info)
		return Double(info.numer) / Double(info.denom) / 1e9
	}()

	var activationKey: ActivationKey { didSet { keyChanged() } }

	/// Raw flags after every modifier change, including a key-up that macOS never delivered.
	var onFlagsChanged: ((UInt64) -> Void)?
	var onMouseDown: ((TimeInterval) -> ClickDecision)?
	var onMouseUp: ((TimeInterval) -> ClickDecision)?
	var isFrozen: (() -> Bool)?
	/// macOS turned the tap off. Treat it as key up, then read `isRunning`: false means Accessibility is gone.
	var onDisabled: (() -> Void)?

	var isRunning: Bool {
		guard let tap, let moves else { return false }
		return CGEvent.tapIsEnabled(tap: tap) && (!needsMoves || CGEvent.tapIsEnabled(tap: moves))
	}

	private var tap: CFMachPort?
	/// On only while `needsMoves`, or every move of the mouse would wake MacTweaks all day.
	private var moves: CFMachPort?
	private var runLoopSources: [CFRunLoopSource] = []
	private var keyCheck: Timer?
	private var rawFlags: UInt64 = 0
	private var press: ClickDecision? { didSet { updateMoves() } }

	init(activationKey: ActivationKey) { self.activationKey = activationKey }

	deinit { stop() }

	/// False without Accessibility. Never makes macOS ask for it.
	func start() -> Bool {
		if isRunning { return true }
		stop()
		guard AXIsProcessTrusted() else { return false }

		tap = makeTap([.flagsChanged, .leftMouseDown, .leftMouseUp])
		moves = makeTap([.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged])
		updateMoves()
		if tap != nil, moves != nil { return true }

		stop()
		return false
	}

	private func makeTap(_ events: [CGEventType]) -> CFMachPort? {
		let mask = events.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
		let callback: CGEventTapCallBack = { _, type, event, info in
			guard let info else { return Unmanaged.passUnretained(event) }

			return Unmanaged<EventTap>.fromOpaque(info).takeUnretainedValue().handle(type, event) ? Unmanaged.passUnretained(event) : nil
		}
		let context = Unmanaged.passUnretained(self).toOpaque()
		guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: callback, userInfo: context) else { return nil }

		if let source = CFMachPortCreateRunLoopSource(nil, tap, 0) {
			CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
			runLoopSources.append(source)
		}
		return tap
	}

	func stop() {
		runLoopSources.forEach { CFRunLoopRemoveSource(CFRunLoopGetMain(), $0, .commonModes) }
		for tap in [tap, moves].compactMap({ $0 }) {
			CGEvent.tapEnable(tap: tap, enable: false)
			CFMachPortInvalidate(tap)
		}
		(tap, moves, runLoopSources) = (nil, nil, [])
		endPress()
		forgetKey()
	}

	/// The pointer is only held while the key is down. A press the pad answered can outlast the key, and its drags belong to it.
	private var needsMoves: Bool { activationKey.matches(rawFlags: rawFlags) || press.map { $0 != .passThrough } ?? false }

	private func updateMoves() {
		guard let moves, CGEvent.tapIsEnabled(tap: moves) != needsMoves else { return }
		CGEvent.tapEnable(tap: moves, enable: needsMoves)
	}

	/// False swallows the event.
	private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
		if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
			// Also comes when `updateMoves` turns the second tap off.
			if !isRunning { wasDisabled() }
			return true
		}
		guard event.getIntegerValueField(.eventSourceUserData) != Self.ownEventTag else { return true }

		switch type {
		case .flagsChanged:
			flagsChanged(to: event.flags.rawValue)
			return true
		case .leftMouseDown:
			press = onMouseDown?(Self.uptime(of: event))
			return apply(press, to: event)
		case .leftMouseUp:
			press = nil
			return apply(onMouseUp?(Self.uptime(of: event)), to: event)
		case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
			if isFrozen?() == true { return false }
			return type != .leftMouseDragged || apply(press, to: event)
		default: return true
		}
	}

	private func apply(_ decision: ClickDecision?, to event: CGEvent) -> Bool {
		if decision == .passThroughPlain { event.flags = CGEventFlags(rawValue: activationKey.removed(from: event.flags.rawValue)) }
		return decision != .swallow
	}

	private func flagsChanged(to flags: UInt64) {
		rawFlags = flags
		keyChanged()
		onFlagsChanged?(flags)
	}

	private func wasDisabled() {
		// Key up comes first, so that ending the press below can't run a button.
		flagsChanged(to: 0)
		// Without the grant an active tap can stall input for the whole Mac, so it has to go.
		if AXIsProcessTrusted(), let tap { CGEvent.tapEnable(tap: tap, enable: true) } else { stop() }
		// The button may have gone up, and down again, while the tap was off. An extra up is harmless to an app, a missing one is not.
		endPress()
		onDisabled?()
	}

	private func endPress() {
		guard press != nil else { return }

		press = nil
		_ = onMouseUp?(ProcessInfo.processInfo.systemUptime)
	}

	private func forgetKey() {
		rawFlags = 0
		keyChanged()
	}

	private func keyChanged() {
		updateMoves()
		updateKeyCheck()
	}

	/// While the key is held, checks that it still is: a key-up can get lost, for example behind a password prompt.
	private func updateKeyCheck() {
		guard activationKey.matches(rawFlags: rawFlags) else {
			keyCheck?.invalidate()
			return keyCheck = nil
		}
		guard keyCheck == nil else { return }

		let timer = Timer(timeInterval: Self.keyCheckInterval, repeats: true) { [weak self] _ in
			let flags = CGEventSource.flagsState(.hidSystemState).rawValue
			if let self, !activationKey.mayBeDown(rawFlags: flags) { flagsChanged(to: flags) }
		}
		RunLoop.main.add(timer, forMode: .common)
		keyCheck = timer
	}

	/// Event timestamps are documented as nanoseconds but can be Mach ticks. Whichever is close to now wins.
	private static func uptime(of event: CGEvent) -> TimeInterval {
		let now = ProcessInfo.processInfo.systemUptime
		let stamp = Double(event.timestamp)
		return [stamp / 1e9, stamp * secondsPerTick].first { abs(now - $0) < maxEventAge } ?? now
	}
}
