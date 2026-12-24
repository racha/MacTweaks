import AppKit
import MacTweaksCore

extension ModifierKind {
	var symbol: String {
		switch self {
		case .command: "⌘"
		case .option: "⌥"
		case .control: "⌃"
		case .shift: "⇧"
		case .fn: "fn"
		}
	}

	var title: String {
		switch self {
		case .command: "Command"
		case .option: "Option"
		case .control: "Control"
		case .shift: "Shift"
		case .fn: "Globe (fn)"
		}
	}
}

extension KeySide {
	var title: String {
		switch self {
		case .left: "Left"
		case .right: "Right"
		case .either: "Either"
		}
	}
}

extension ActivationKey {
	/// Such as "right ⌘" or "⌃ + left ⌥".
	var label: String {
		keys.map { key in key.side == .either || key.kind == .fn ? key.kind.symbol : "\(key.side.title.lowercased()) \(key.kind.symbol)" }.joined(separator: " + ")
	}
}

extension KeyCombo {
	private static let displayOrder: [ModifierKind] = [.fn, .control, .option, .shift, .command]
	private static let namedKeys: [UInt16: String] = [
		36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋", 71: "Clear", 76: "⌤", 114: "Help", 115: "↖", 116: "⇞", 117: "⌦", 119: "↘", 121: "⇟",
		123: "←", 124: "→", 125: "↓", 126: "↑",
		122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
		105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
	]

	var label: String {
		Self.displayOrder.filter(modifiers.contains).map { $0 == .fn ? "fn " : $0.symbol }.joined() + keyName
	}

	private var keyName: String {
		if let name = Self.namedKeys[keyCode] { return name }

		// AppKit translates the code with the current keyboard layout, so AZERTY and QWERTZ read right.
		let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true)
		event?.flags = []
		let characters = event.flatMap(NSEvent.init(cgEvent:))?.charactersIgnoringModifiers?.uppercased() ?? ""
		return characters.isEmpty ? "Key \(keyCode)" : characters
	}
}
