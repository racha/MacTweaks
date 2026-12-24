import Carbon.HIToolbox
import MacTweaksCore

/// What a `PadAction` comes down to on this Mac.
enum ActionCommand {
	case nothing
	case keys(KeyCombo), media(MediaKey), type(String), switchToLastApp
	case missionControl(arguments: [String])
	case run(tool: String, arguments: [String])
	case openApp(bundleID: String), openFile(path: String), openFolder(path: String), openLink(String)
}

extension PadAction {
	/// Main thread only: letters are looked up in the current keyboard layout.
	var command: ActionCommand {
		switch self {
		case .none: .nothing

		case .playPause: .media(.play)
		case .nextTrack: .media(.next)
		case .previousTrack: .media(.previous)
		case .volumeUp: .media(.soundUp)
		case .volumeDown: .media(.soundDown)
		case .mute: .media(.mute)
		case .brightnessUp: .media(.brightnessUp)
		case .brightnessDown: .media(.brightnessDown)

		case .sleepDisplay: .run(tool: "/usr/bin/pmset", arguments: ["displaysleepnow"])
		case .lockScreen: .keys(.letter("q", [.control, .command]))
		case .screenshotScreen: .keys(.key(kVK_ANSI_3, [.shift, .command]))
		case .screenshotSelection: .keys(.key(kVK_ANSI_4, [.shift, .command]))
		case .screenshotToolbar: .keys(.key(kVK_ANSI_5, [.shift, .command]))

		case .missionControl: .missionControl(arguments: [])
		case .showDesktop: .missionControl(arguments: ["1"])
		case .appWindows: .missionControl(arguments: ["2"])
		case .spotlight: .keys(.key(kVK_Space, [.command]))

		case .copy: .keys(.letter("c", [.command]))
		case .paste: .keys(.letter("v", [.command]))
		case .cut: .keys(.letter("x", [.command]))
		case .undo: .keys(.letter("z", [.command]))
		case .redo: .keys(.letter("z", [.shift, .command]))
		case .selectAll: .keys(.letter("a", [.command]))

		case .newTab: .keys(.letter("t", [.command]))
		case .closeTab: .keys(.letter("w", [.command]))
		case .nextTab: .keys(.key(kVK_Tab, [.control]))
		case .previousTab: .keys(.key(kVK_Tab, [.control, .shift]))
		case .back: .keys(.letter("[", [.command]))
		case .forward: .keys(.letter("]", [.command]))
		case .reload: .keys(.letter("r", [.command]))
		case .minimize: .keys(.letter("m", [.command]))
		case .fullScreen: .keys(.letter("f", [.control, .command]))
		case .lastApp: .switchToLastApp

		case .openApp(let bundleID): .openApp(bundleID: bundleID)
		case .openFile(let path): .openFile(path: path)
		case .openFolder(let path): .openFolder(path: path)
		case .openLink(let url): .openLink(url)
		case .shortcut(let combo): .keys(combo)
		case .typeText(let text): .type(text)
		// "--" keeps a name that starts with a dash from being read as an option.
		case .runShortcut(let name): .run(tool: Tool.shortcuts, arguments: ["run", "--", name])
		}
	}
}

extension KeyCombo {
	static func key(_ code: Int, _ modifiers: [ModifierKind]) -> KeyCombo { KeyCombo(keyCode: UInt16(code), modifiers: modifiers) }

	/// Only for characters in the ANSI table of `KeyLayout`.
	static func letter(_ character: Character, _ modifiers: [ModifierKind]) -> KeyCombo {
		guard let code = KeyLayout.currentCode(for: character) ?? KeyLayout.ansiCode(for: character) else {
			preconditionFailure("No key code for \(character)")
		}

		return KeyCombo(keyCode: code, modifiers: modifiers)
	}

	/// ⌘= where "=" has its own key, ⌘+ where "+" has one, as on German keyboards.
	static var zoomIn: KeyCombo {
		guard KeyLayout.currentCode(for: "=") == nil, let plus = KeyLayout.currentCode(for: "+") else { return .letter("=", [.command]) }

		return KeyCombo(keyCode: plus, modifiers: [.command])
	}
}
