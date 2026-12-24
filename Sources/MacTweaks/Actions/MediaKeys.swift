import AppKit

/// The special keys of the top row. Raw values are the NX_KEYTYPE constants.
enum MediaKey: Int {
	case soundUp = 0, soundDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7
	case play = 16, next = 17, previous = 18
	case illuminationUp = 21, illuminationDown = 22
}

extension KeyPoster {
	private static let auxControlButtons: Int16 = 8
	private static let keyDownState = 0xA
	private static let keyUpState = 0xB

	func press(_ key: MediaKey) {
		for state in [Self.keyDownState, Self.keyUpState] {
			let event = NSEvent.otherEvent(
				with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)), timestamp: 0,
				windowNumber: 0, context: nil, subtype: Self.auxControlButtons, data1: key.rawValue << 16 | state << 8, data2: -1
			)
			post(event?.cgEvent)
		}
	}
}
