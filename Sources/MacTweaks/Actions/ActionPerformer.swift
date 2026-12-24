import AppKit
import Carbon.HIToolbox
import MacTweaksCore

/// Runs what the engine decides. Call it on the main thread; the work happens in order on its own queue, so the event tap never waits.
final class ActionPerformer: ActionPerforming {
	let haptics = Haptics()
	var playsVolumeSound = false

	private let queue = DispatchQueue(label: "app.mactweaks.actions", qos: .userInteractive)
	private let keys = KeyPoster()
	private lazy var sliders = SliderDriver(queue: queue, keys: keys) { [unowned self] in perform($0) }
	private let volumeSound = VolumeSound()
	private var isSliding = false
	private var slideVolumeChange: VolumeChange?

	func perform(_ action: PadAction) {
		let command = action.command
		queue.async { [keys] in Self.run(command, keys) }
		guard action == .volumeUp || action == .volumeDown else { return }

		// A slider that steps with keys makes its sound when it ends, like any other.
		if isSliding { slideVolumeChange = .keys } else { playVolumeSound(after: .keys) }
	}

	func sliderBegan(_ action: SliderAction) -> Double? {
		isSliding = true
		slideVolumeChange = nil
		return sliders.began(action)
	}

	func sliderSet(_ action: SliderAction, level: Double) {
		if action == .volume { slideVolumeChange = .level }
		sliders.set(action, level: level)
	}

	func sliderScroll(deltaPixels: Double, horizontal: Bool) { sliders.scroll(deltaPixels: deltaPixels, horizontal: horizontal) }

	func sliderStep(_ action: SliderAction, direction: Int) { sliders.step(action, direction: direction) }

	func sliderEnded(_ action: SliderAction) {
		queue.async { [keys] in keys.releaseCommand() }
		isSliding = false
		if let slideVolumeChange { playVolumeSound(after: slideVolumeChange) }
	}

	func feel(_ haptic: Haptic, on deviceID: Int) { haptics.feel(haptic, on: deviceID) }

	/// Returns once no synthetic key is down. Without Accessibility they stay down until a later call.
	func releaseHeldKeys() { queue.sync { keys.releaseCommand() } }

	/// Names from the Shortcuts app; empty when there are none or the tool fails.
	static func availableShortcuts() async -> [String] {
		await withCheckedContinuation { continuation in
			DispatchQueue.global(qos: .userInitiated).async {
				let output = Tool.output(of: Tool.shortcuts, ["list"]) ?? ""
				continuation.resume(returning: output.split(separator: "\n").map(String.init))
			}
		}
	}

	/// Goes through the action queue, so the key or the last level is out before the sound.
	private func playVolumeSound(after change: VolumeChange) {
		guard playsVolumeSound else { return }

		queue.async { [sliders, volumeSound] in
			sliders.finishVolume()
			volumeSound.play(after: change)
		}
	}

	private static func run(_ command: ActionCommand, _ keys: KeyPoster) {
		switch command {
		case .nothing: break
		case .keys(let combo): keys.press(combo)
		case .media(let key): keys.press(key)
		case .type(let text): keys.type(text)
		case .switchToLastApp:
			keys.holdCommand()
			keys.press(.key(kVK_Tab, [.command]))
			keys.releaseCommand()
		case .missionControl(let arguments): SystemActions.openMissionControl(arguments: arguments)
		case .run(let tool, let arguments): Tool.run(tool, arguments) { if !$0 { beep() } }
		case .openApp(let bundleID): SystemActions.openApp(bundleID: bundleID)
		case .openFile(let path): SystemActions.openPath(path, folder: false)
		case .openFolder(let path): SystemActions.openPath(path, folder: true)
		case .openLink(let text): SystemActions.openLink(text)
		}
	}
}
