import Carbon.HIToolbox
import Foundation
import MacTweaksCore

/// Reads and writes one device level. Writes run on the action queue, at most `writesPerSecond`, and the last level always lands.
final class LevelControl {
	private static let writesPerSecond = 60.0

	private let queue: DispatchQueue
	private let read: () -> Double?
	private let write: (Double) -> Bool

	private var isUnsupported = false // main thread
	private var pending: Double? // action queue
	private var lastWrite = DispatchTime(uptimeNanoseconds: 0) // action queue

	/// `write` returns false when the device refused. From then on the slider steps with media keys until MacTweaks restarts.
	init(queue: DispatchQueue, read: @escaping () -> Double?, write: @escaping (Double) -> Bool) {
		self.queue = queue
		self.read = read
		self.write = write
	}

	func level() -> Double? { isUnsupported ? nil : read() }

	func set(_ level: Double) {
		guard !isUnsupported else { return }

		queue.async { [self] in
			let isScheduled = pending != nil
			pending = min(max(level, 0), 1)
			if !isScheduled { queue.asyncAfter(deadline: max(.now(), lastWrite + 1 / Self.writesPerSecond), execute: flush) }
		}
	}

	/// Writes the last level now instead of when it is due. Call it on the action queue.
	func flush() {
		guard let level = pending else { return }

		pending = nil
		lastWrite = .now()
		if !write(level) { DispatchQueue.main.async { self.isUnsupported = true } }
	}
}

/// Everything a slider does. Called on the main thread.
final class SliderDriver {
	private let queue: DispatchQueue
	private let keys: KeyPoster
	private let perform: (PadAction) -> Void
	private let seek = Seek()

	private let volume: LevelControl
	private let brightness: LevelControl
	private let keyboardBrightness: LevelControl
	private var scrollRemainder = 0.0

	init(queue: DispatchQueue, keys: KeyPoster, perform: @escaping (PadAction) -> Void) {
		self.queue = queue
		self.keys = keys
		self.perform = perform
		// Never marked unsupported: the output device can change at any time, and `level` checks the current one.
		volume = LevelControl(queue: queue, read: Volume.level) { Volume.set($0); return true }
		brightness = LevelControl(queue: queue, read: Brightness.level, write: Brightness.set)
		keyboardBrightness = LevelControl(queue: queue, read: KeyboardBrightness.level, write: KeyboardBrightness.set)
	}

	func began(_ action: SliderAction) -> Double? {
		scrollRemainder = 0
		return levelControl(for: action)?.level()
	}

	func set(_ action: SliderAction, level: Double) { levelControl(for: action)?.set(level) }

	/// Call it on the action queue.
	func finishVolume() { volume.flush() }

	func scroll(deltaPixels: Double, horizontal: Bool) {
		let total = scrollRemainder + deltaPixels
		let pixels = total.rounded(.towardZero)
		scrollRemainder = total - pixels
		guard pixels != 0 else { return }

		// macOS applies this setting to real trackpads only, not to posted events.
		let isNatural = UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool ?? true
		// Positive wheel values move the content down and right.
		let delta = Int32(clamping: Int(isNatural == horizontal ? pixels : -pixels))
		queue.async { [keys] in keys.scroll(vertical: horizontal ? 0 : delta, horizontal: horizontal ? delta : 0) }
	}

	func step(_ action: SliderAction, direction: Int) {
		let isUp = direction > 0
		switch action {
		case .volume: perform(isUp ? .volumeUp : .volumeDown)
		case .brightness: perform(isUp ? .brightnessUp : .brightnessDown)
		case .keyboardBrightness: queue.async { [keys] in keys.press(isUp ? .illuminationUp : .illuminationDown) }
		case .scroll: break
		case .zoom: perform(.shortcut(isUp ? .zoomIn : .letter("-", [.command])))
		case .switchApps:
			queue.async { [keys] in
				keys.holdCommand()
				keys.press(.key(kVK_Tab, isUp ? [.command] : [.command, .shift]))
			}
		case .switchTabs: perform(isUp ? .nextTab : .previousTab)
		case .switchDesktops: perform(.shortcut(.key(isUp ? kVK_RightArrow : kVK_LeftArrow, [.control])))
		case .undoRedo: perform(isUp ? .redo : .undo)
		case .trackPosition: seek.step(direction: isUp ? 1 : -1)
		case .custom(let up, let down): perform(isUp ? up : down)
		}
	}

	private func levelControl(for action: SliderAction) -> LevelControl? {
		switch action {
		case .volume: volume
		case .brightness: brightness
		case .keyboardBrightness: keyboardBrightness
		case .scroll, .zoom, .switchApps, .switchTabs, .switchDesktops, .undoRedo, .trackPosition, .custom: nil
		}
	}
}
