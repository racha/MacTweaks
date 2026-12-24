import AppKit
import MacTweaksCore

/// `MacTweaks --selftest-actions`: checks what can be checked without posting a key. Puts every level back.
enum ActionSelfTest {
	private static let tolerance = 0.03
	private static let change = 0.1
	private static let settleTime = 0.3

	private static let keyActions: [PadAction] = [
		.playPause, .nextTrack, .previousTrack, .volumeUp, .volumeDown, .mute, .brightnessUp, .brightnessDown, .lockScreen,
		.screenshotScreen, .screenshotSelection, .screenshotToolbar, .spotlight, .copy, .paste, .cut, .undo, .redo, .selectAll,
		.newTab, .closeTab, .nextTab, .previousTab, .back, .forward, .reload, .minimize, .fullScreen,
		.shortcut(KeyCombo(keyCode: 0, modifiers: [.command])),
	]

	private static var failures = 0

	static func run() -> Never {
		let performer = ActionPerformer()
		let wasMuted = Volume.isMuted
		Volume.isMuted = true
		let canMute = Volume.isMuted
		checkLevel("volume", .volume, performer, read: Volume.level)
		check(!canMute || !Volume.isMuted, "raising the volume did not unmute")
		Volume.isMuted = wasMuted
		check(Volume.isMuted == wasMuted, "mute was not restored")
		checkLevel("brightness", .brightness, performer, read: Brightness.level)
		checkLevel("keyboard brightness", .keyboardBrightness, performer, read: KeyboardBrightness.level)
		checkKeys()
		checkLinks()
		checkText()
		print(failures == 0 ? "All checks passed." : "\(failures) check(s) failed.")
		exit(failures == 0 ? 0 : 1)
	}

	private static func checkLevel(_ name: String, _ action: SliderAction, _ performer: ActionPerformer, read: () -> Double?) {
		guard let before = performer.sliderBegan(action) else { return print("\(name): not supported by this hardware, skipped") }

		let target = before > 0.5 ? before - change : before + change
		// Two quick writes: the second must win over the throttle.
		performer.sliderSet(action, level: (before + target) / 2)
		performer.sliderSet(action, level: target)
		settle()
		let readBack = read() ?? -1
		performer.sliderSet(action, level: before)
		settle()
		let restored = read() ?? -1
		print(String(format: "%@: before %.3f, set %.3f, read back %.3f, restored %.3f", name, before, target, readBack, restored))
		check(abs(readBack - target) <= tolerance, "\(name) did not take the level")
		check(abs(restored - before) <= tolerance, "\(name) was not restored")
	}

	private static func checkKeys() {
		for action in keyActions {
			switch action.command {
			case .keys(let combo): print("\(action): key \(combo.keyCode) \(combo.modifiers.map(\.rawValue))")
			case .media(let key): print("\(action): media key \(key.rawValue)")
			default: check(false, "\(action) has no key")
			}
		}
		for character in "acfmqrtvwxz[]=-" {
			check(KeyLayout.ansiCode(for: character) != nil, "\(character) has no ANSI key code")
			if KeyLayout.currentCode(for: character) == nil { print("\(character): not on this keyboard layout, using the ANSI key") }
		}
		print("zoom in: key \(KeyCombo.zoomIn.keyCode)")
	}

	private static func checkLinks() {
		let links = [
			"example.com/a?b=1": "https://example.com/a?b=1", "localhost:3000": "https://localhost:3000", "http://example.com": "http://example.com",
			" mailto:a@example.com ": "mailto:a@example.com", "file:///etc/hosts": nil, "FILE:/etc/hosts": nil, "/etc/hosts": nil,
			"mactweaks-unknown://x": nil, "javascript:alert(1)": nil, "": nil,
		]
		for (text, expected) in links {
			let result = SystemActions.linkURL(from: text)?.absoluteString
			check(result == expected, "link \"\(text)\" became \(result ?? "nothing")")
		}
	}

	private static func checkText() {
		let text = String(repeating: "a", count: 19) + "👩‍👩‍👧 done"
		let chunks = KeyPoster.chunks(of: text)
		check(chunks.allSatisfy { $0.count <= 20 && String(utf16CodeUnits: $0, count: $0.count).utf16.elementsEqual($0) }, "text chunks are too long or cut")
		check(chunks.flatMap { $0 } == Array(text.utf16), "text chunks lose characters")
	}

	private static func check(_ passed: Bool, _ message: String) {
		guard !passed else { return }

		failures += 1
		print("FAILED: \(message)")
	}

	private static func settle() { RunLoop.main.run(until: Date() + settleTime) }
}
