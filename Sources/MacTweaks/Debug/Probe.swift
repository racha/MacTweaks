import AppKit
import CMultitouch
import MacTweaksCore

/// `MacTweaks --probe [output file]`: prints what this Mac's trackpad and event taps really deliver.
enum Probe {
	private static var session: ProbeSession?

	static func run(outputPath: String?) -> Never {
		NSApplication.shared.setActivationPolicy(.accessory)
		let session = ProbeSession(outputPath: outputPath)
		self.session = session
		session.start()
		NSApplication.shared.run()
		exit(0)
	}

	// The callback carries no context pointer, so it reaches the session through the static.
	fileprivate static let frameCallback: CMTFrameCallback = { device, touches, count, timestamp, _ in
		let copy = Array(UnsafeBufferPointer(start: touches, count: Int(count)))
		let deviceID = CMTDeviceGetID(device)
		let uptime = ProcessInfo.processInfo.systemUptime
		DispatchQueue.main.async { session?.received(copy, deviceID: deviceID, timestamp: timestamp, uptime: uptime) }
		return 0
	}
}

private final class ProbeSession {
	private static let eventTag: Int64 = 0x4850_4144
	private static let printInterval = 0.1
	private static let tapMaxDuration = 0.6
	private static let tapMaxTravel = 0.03
	private static let topThird = 2.0 / 3
	private static let tabKeyCode: CGKeyCode = 48

	private let output: FileHandle?
	private var devices: [CMTDevice] = []
	private var signals: [DispatchSourceSignal] = []
	private var activeTap: CFMachPort?
	private var listenTap: CFMachPort?

	private var lastPrint = 0.0
	private var touchStart: (time: Double, point: CGPoint)?
	private var touchIsTap = false
	private var postedTab = false

	private var frozenAt: CGPoint?
	private var swallowedMoves = 0
	private var largestDrift = 0.0

	init(outputPath: String?) {
		if let outputPath { FileManager.default.createFile(atPath: outputPath, contents: nil) }
		output = outputPath.flatMap { FileHandle(forWritingAtPath: $0) }
		if let outputPath, output == nil { log("Can't write to \(outputPath), printing here only.") }
	}

	func start() {
		log("MacTweaks probe, pid \(getpid()). Press Ctrl-C to stop.")
		stopOnSignals()
		startDevices()
		startTaps()
	}

	func received(_ touches: [CMTTouch], deviceID: UInt64, timestamp: Double, uptime: Double) {
		detectTap(touches.filter { $0.state == 3 || $0.state == 4 }, uptime: uptime)
		guard uptime - lastPrint >= Self.printInterval else { return }

		lastPrint = uptime
		let contacts = touches.map { touch in
			String(
				format: "[id %d state %d x %.3f y %.3f size %.2f angle %.2f density %.2f]",
				touch.identifier, touch.state, touch.x, touch.y, touch.size, touch.angle, touch.density
			)
		}
		let clock = String(format: "t %.3f uptime-t %+.4f", timestamp, uptime - timestamp)
		log("touch device \(deviceID) \(clock) count \(touches.count) \(contacts.joined(separator: " "))")
	}

	private func log(_ line: String) {
		let data = Data((line + "\n").utf8)
		try? FileHandle.standardOutput.write(contentsOf: data)
		try? output?.write(contentsOf: data)
	}

	private func stopOnSignals() {
		signals = [SIGINT, SIGTERM].map { number in
			signal(number, SIG_IGN)
			let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
			source.setEventHandler { [weak self] in self?.stop() }
			source.resume()
			return source
		}
	}

	private func stop() {
		for device in devices {
			CMTUnregisterFrameCallback(device, Probe.frameCallback)
			CMTDeviceStop(device)
		}
		log("Probe stopped.")
		exit(0)
	}

	private func startDevices() {
		guard CMTAvailable() else { return log("MultitouchSupport: missing. Skipped: touch frames, posted ⌃Tab.") }

		devices = CMTCopyDevices() as? [CMTDevice] ?? []
		log("MultitouchSupport: loaded, \(devices.count) device(s)")
		for device in devices {
			var (width, height): (Int32, Int32) = (0, 0)
			let hasSize = CMTDeviceGetSurfaceSize(device, &width, &height)
			let size = hasSize ? String(format: "%.1f x %.1f mm", Double(width) / 100, Double(height) / 100) : "unknown size"
			CMTRegisterFrameCallback(device, Probe.frameCallback)
			let started = CMTDeviceStart(device)
			log("device \(CMTDeviceGetID(device)): \(CMTDeviceIsBuiltIn(device) ? "built-in" : "external"), \(size), \(started ? "started" : "failed to start")")
		}
	}

	// MARK: Event taps

	private func startTaps() {
		// Creating a tap without the grant could make macOS show a permission prompt.
		guard AXIsProcessTrusted() else {
			log("Accessibility: not granted. Skipped: pointer freeze, posted ⌃Tab and its flags. Touch frames still print.")
			return log("The grant belongs to the app that started the probe. From a terminal that is the terminal app.")
		}

		activeTap = makeTap(at: .cgSessionEventTap, options: .defaultTap, events: [.flagsChanged, .mouseMoved, .leftMouseDragged]) { session, type, event in
			session.handleActive(type, event)
		}
		// Downstream of the session tap, so it sees the posted keys as apps get them.
		listenTap = makeTap(at: .cgAnnotatedSessionEventTap, options: .listenOnly, events: [.keyDown, .keyUp]) { session, type, event in
			session.handleListen(type, event)
			return true
		}
		log("Accessibility: granted. Freeze tap: \(activeTap == nil ? "failed" : "running"). Listen-only tap: \(listenTap == nil ? "failed" : "running").")
		log("Hold right ⌘ and slide to test the freeze. While holding it, tap once in the top third to post ⌃Tab.")
	}

	private func handleActive(_ type: CGEventType, _ event: CGEvent) -> Bool {
		if type == .flagsChanged {
			let held = ActivationKey().matches(rawFlags: event.flags.rawValue)
			if held != (frozenAt != nil) { held ? freeze(at: event.location) : unfreeze() }
			return true
		}
		guard let frozenAt else { return true }

		let location = CGEvent(source: nil)?.location ?? frozenAt
		largestDrift = max(largestDrift, hypot(location.x - frozenAt.x, location.y - frozenAt.y))
		swallowedMoves += 1
		CGWarpMouseCursorPosition(frozenAt)
		return false
	}

	private func handleListen(_ type: CGEventType, _ event: CGEvent) {
		// Only our own events: the user's typing is never logged.
		guard event.getIntegerValueField(.eventSourceUserData) == Self.eventTag else { return }

		let flags = event.flags
		let names = [(CGEventFlags.maskCommand, "⌘"), (.maskControl, "⌃"), (.maskAlternate, "⌥"), (.maskShift, "⇧")]
		let seen = names.filter { flags.contains($0.0) }.map(\.1).joined()
		let verdict = flags.contains(.maskCommand) ? "LEAK: the held ⌘ got in" : "clean"
		log("posted ⌃Tab \(type == .keyDown ? "down" : "up"): flags 0x\(String(flags.rawValue, radix: 16)) \(seen), \(verdict)")
	}

	private func freeze(at point: CGPoint) {
		frozenAt = point
		swallowedMoves = 0
		largestDrift = 0
		log(String(format: "right ⌘ down: pointer frozen at %.0f, %.0f", point.x, point.y))
	}

	private func unfreeze() {
		frozenAt = nil
		log(String(format: "right ⌘ up: %d moves swallowed, largest drift before a warp %.1f pt", swallowedMoves, largestDrift))
	}

	private typealias TapHandler = (ProbeSession, CGEventType, CGEvent) -> Bool

	/// Handler returns false to swallow the event.
	private func makeTap(at location: CGEventTapLocation, options: CGEventTapOptions, events: [CGEventType], handler: @escaping TapHandler) -> CFMachPort? {
		let mask = events.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
		let context = Unmanaged.passRetained(TapContext(session: self, handler: handler)).toOpaque()
		let tap = CGEvent.tapCreate(tap: location, place: .tailAppendEventTap, options: options, eventsOfInterest: mask, callback: { _, type, event, info in
			guard let info else { return Unmanaged.passUnretained(event) }

			let context = Unmanaged<TapContext>.fromOpaque(info).takeUnretainedValue()
			if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
				context.session.tapsWereDisabled()
				return Unmanaged.passUnretained(event)
			}
			return context.handler(context.session, type, event) ? Unmanaged.passUnretained(event) : nil
		}, userInfo: context)
		guard let tap else { return nil }

		CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
		return tap
	}

	private func tapsWereDisabled() {
		log("macOS disabled an event tap, turning it back on.")
		if frozenAt != nil { unfreeze() }
		for tap in [activeTap, listenTap].compactMap({ $0 }) { CGEvent.tapEnable(tap: tap, enable: true) }
	}

	private final class TapContext {
		let session: ProbeSession
		let handler: TapHandler

		init(session: ProbeSession, handler: @escaping TapHandler) {
			self.session = session
			self.handler = handler
		}
	}

	// MARK: Posted ⌃Tab

	private func detectTap(_ contacts: [CMTTouch], uptime: Double) {
		guard let contact = contacts.first else {
			if let touchStart, touchIsTap, uptime - touchStart.time < Self.tapMaxDuration, touchStart.point.y > Self.topThird { postTabOnce() }
			touchStart = nil
			return
		}

		let point = CGPoint(x: Double(contact.x), y: Double(contact.y))
		if touchStart == nil {
			touchStart = (uptime, point)
			touchIsTap = true
		}
		guard let start = touchStart?.point else { return }
		if contacts.count > 1 || hypot(point.x - start.x, point.y - start.y) > Self.tapMaxTravel { touchIsTap = false }
	}

	private func postTabOnce() {
		// Only meaningful while right ⌘ is physically down: that is the leak being measured.
		guard frozenAt != nil, !postedTab else { return }

		postedTab = true
		let source = CGEventSource(stateID: .privateState)
		for keyDown in [true, false] {
			let event = CGEvent(keyboardEventSource: source, virtualKey: Self.tabKeyCode, keyDown: keyDown)
			event?.flags = .maskControl
			event?.setIntegerValueField(.eventSourceUserData, value: Self.eventTag)
			event?.post(tap: .cgSessionEventTap)
		}
		log("tap in the top third: posted ⌃Tab")
	}
}
