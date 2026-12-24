import ApplicationServices
import Carbon.HIToolbox
import Foundation
import MacTweaksCore

/// Turns a character into a key code of the current keyboard layout. Main thread only, as Text Input Sources requires.
enum KeyLayout {
	private static let ansi: [Character: Int] = [
		"a": kVK_ANSI_A, "c": kVK_ANSI_C, "f": kVK_ANSI_F, "m": kVK_ANSI_M, "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "t": kVK_ANSI_T,
		"v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X, "z": kVK_ANSI_Z,
		"[": kVK_ANSI_LeftBracket, "]": kVK_ANSI_RightBracket, "=": kVK_ANSI_Equal, "-": kVK_ANSI_Minus,
	]

	// The keypad starts above this. Its "=" and "-" would otherwise win on layouts that need Shift for them.
	private static let mainBlock: Range<UInt16> = 0..<51

	static func ansiCode(for character: Character) -> UInt16? { ansi[character].map(UInt16.init) }

	static func currentCode(for character: Character) -> UInt16? {
		guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue() else { return nil }

		return code(for: character, in: source)
	}

	static func code(for character: Character, in source: TISInputSource) -> UInt16? {
		guard let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }

		let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
		return data.withUnsafeBytes { buffer in
			guard let layout = buffer.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }

			return mainBlock.first { translate($0, layout) == String(character) }
		}
	}

	// Translated as if ⌘ were down: that is what apps match shortcuts against, and it gives Latin letters on Cyrillic and similar layouts.
	private static func translate(_ code: UInt16, _ layout: UnsafePointer<UCKeyboardLayout>) -> String? {
		var deadKeys: UInt32 = 0
		var length = 0
		var units = [UniChar](repeating: 0, count: 4)
		let status = UCKeyTranslate(
			layout, code, UInt16(kUCKeyActionDisplay), UInt32(cmdKey >> 8), UInt32(LMGetKbdType()),
			OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, units.count, &length, &units
		)
		return status == noErr ? String(utf16CodeUnits: units, count: length) : nil
	}
}

/// Posts synthetic keys. Used from the action queue only.
final class KeyPoster {
	private static let maxTextUnits = 20
	private static let switcherDelay = 0.08
	private static let modifierCodes = [
		kVK_Command, kVK_RightCommand, kVK_Shift, kVK_RightShift, kVK_Option, kVK_RightOption, kVK_Control, kVK_RightControl, kVK_Function,
	].map(CGKeyCode.init)

	private let source = CGEventSource(stateID: .privateState)
	private var commandHeld = false
	private var lifted: [CGKeyCode] = []

	func press(_ combo: KeyCombo) {
		withActivationReleased {
			for keyDown in [true, false] {
				let event = CGEvent(keyboardEventSource: source, virtualKey: combo.keyCode, keyDown: keyDown)
				// Arrow and function keys carry fn and keypad bits of their own, which system shortcuts check for.
				let ownFlags = event?.flags.intersection([.maskSecondaryFn, .maskNumericPad]) ?? []
				event?.flags = combo.modifiers.reduce(ownFlags) { $0.union($1.eventFlag) }
				post(event)
			}
		}
	}

	func type(_ text: String) {
		withActivationReleased {
			for chunk in Self.chunks(of: text) {
				for keyDown in [true, false] {
					let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: keyDown)
					event?.flags = []
					event?.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
					post(event)
				}
			}
		}
	}

	/// Splits between scalars, so no surrogate pair is ever cut in half.
	static func chunks(of text: String) -> [[UniChar]] {
		text.unicodeScalars.reduce(into: []) { chunks, scalar in
			let units = Array(String(scalar).utf16)
			if let last = chunks.last, last.count + units.count <= maxTextUnits { chunks[chunks.count - 1] += units } else { chunks.append(units) }
		}
	}

	func scroll(vertical: Int32, horizontal: Int32) {
		let event = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: vertical, wheel2: horizontal, wheel3: 0)
		// The held activation key would turn the scroll into a zoom in some apps.
		event?.flags = []
		post(event)
	}

	func post(_ event: CGEvent?) {
		event?.setIntegerValueField(.eventSourceUserData, value: EventTap.ownEventTag)
		event?.post(tap: .cgSessionEventTap)
	}

	// MARK: Held Command

	func holdCommand() {
		guard !commandHeld else { return }

		lifted = liftModifiers()
		commandHeld = true
		post(CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Command), keyDown: true))
	}

	func releaseCommand() {
		// Without the grant macOS drops the key-up, so ⌘ counts as held until it can be released.
		guard commandHeld, AXIsProcessTrusted() else { return }

		// The app switcher misses a ⌘ that goes up right after Tab.
		Thread.sleep(forTimeInterval: Self.switcherDelay)
		commandHeld = false
		postModifierUp(CGKeyCode(kVK_Command))
		restore(lifted)
		lifted = []
	}

	// MARK: Physically held activation key

	/// Hidden default, for Macs where the held activation key leaks into posted shortcuts.
	private func withActivationReleased(_ body: () -> Void) {
		// Lifting now would end the app switcher, and holdCommand has lifted the keys already.
		guard !commandHeld else { return body() }

		let lifted = liftModifiers()
		body()
		restore(lifted)
	}

	private func liftModifiers() -> [CGKeyCode] {
		guard UserDefaults.standard.bool(forKey: "releaseActivationWhilePosting") else { return [] }

		let held = Self.modifierCodes.filter(Self.isPhysicallyDown)
		held.forEach(postModifierUp)
		return held
	}

	private func restore(_ codes: [CGKeyCode]) {
		var flags: CGEventFlags = []
		for code in codes where Self.isPhysicallyDown(code) {
			let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true)
			flags.formUnion(event?.flags ?? [])
			event?.flags = flags
			post(event)
			// Let go between the check and the post: the real key-up came first, so the key would stay stuck.
			if !Self.isPhysicallyDown(code) { postModifierUp(code) }
		}
	}

	private func postModifierUp(_ code: CGKeyCode) {
		let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)
		event?.flags = []
		post(event)
	}

	// The HID state ignores events posted at the session tap, so it still shows the real key.
	private static func isPhysicallyDown(_ code: CGKeyCode) -> Bool { CGEventSource.keyState(.hidSystemState, key: code) }
}

extension ModifierKind {
	fileprivate var eventFlag: CGEventFlags {
		switch self {
		case .command: .maskCommand
		case .option: .maskAlternate
		case .control: .maskControl
		case .shift: .maskShift
		case .fn: .maskSecondaryFn
		}
	}
}
