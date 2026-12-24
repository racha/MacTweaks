import AppKit
import MacTweaksCore
import SwiftUI

struct KeyRecorder: NSViewRepresentable {
	let combo: KeyCombo?
	let onRecord: (KeyCombo) -> Void

	func makeNSView(context: Context) -> KeyRecorderButton { KeyRecorderButton() }

	func updateNSView(_ button: KeyRecorderButton, context: Context) {
		button.combo = combo
		button.onRecord = onRecord
	}
}

final class KeyRecorderButton: NSButton {
	private static let escapeKeyCode: UInt16 = 53
	private static let minimumWidth = 130.0
	private static let modifierFlags: [(ModifierKind, NSEvent.ModifierFlags)] = [
		(.fn, .function), (.control, .control), (.option, .option), (.shift, .shift), (.command, .command),
	]

	var combo: KeyCombo? { didSet { refresh() } }
	var onRecord: ((KeyCombo) -> Void)?

	private var monitor: Any?

	init() {
		super.init(frame: .zero)
		bezelStyle = .rounded
		target = self
		action = #selector(toggle)
		refresh()
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("Not used from a nib") }

	override var acceptsFirstResponder: Bool { true }

	override var intrinsicContentSize: NSSize {
		let size = super.intrinsicContentSize
		return NSSize(width: max(size.width, Self.minimumWidth), height: size.height)
	}

	override func resignFirstResponder() -> Bool {
		stop()
		return super.resignFirstResponder()
	}

	override func viewWillMove(toWindow newWindow: NSWindow?) {
		super.viewWillMove(toWindow: newWindow)
		stop()
		NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
		if let newWindow { NotificationCenter.default.addObserver(self, selector: #selector(stop), name: NSWindow.didResignKeyNotification, object: newWindow) }
	}

	@objc private func toggle() { monitor == nil ? start() : stop() }

	private func start() {
		guard window?.makeFirstResponder(self) == true else { return }

		// A local monitor sees keys before the menus do, so ⌘Q and ⌘W are recorded instead of obeyed.
		monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
			self?.handle(event) == true ? nil : event
		}
		refresh()
	}

	@objc private func stop() {
		if let monitor { NSEvent.removeMonitor(monitor) }
		monitor = nil
		refresh()
	}

	/// True when the event is used up.
	private func handle(_ event: NSEvent) -> Bool {
		guard event.type == .keyDown else {
			// A click on the button itself reaches `toggle`.
			let isInside = event.window == window && bounds.contains(convert(event.locationInWindow, from: nil))
			if !isInside { stop() }
			return false
		}
		guard !event.isARepeat else { return true }

		let combo = Self.combo(for: event)
		stop()
		if combo != KeyCombo(keyCode: Self.escapeKeyCode) { onRecord?(combo) }
		return true
	}

	static func combo(for event: NSEvent) -> KeyCombo {
		// Arrows and F-keys always carry the fn flag, so there it says nothing about the Globe key.
		let isFunctionKey = event.specialKey.map { (0xF700...0xF8FF).contains($0.rawValue) } ?? false
		let modifiers = modifierFlags.filter { kind, flag in event.modifierFlags.contains(flag) && !(kind == .fn && isFunctionKey) }
		return KeyCombo(keyCode: event.keyCode, modifiers: modifiers.map(\.0))
	}

	private func refresh() {
		title = monitor != nil ? "Press keys…" : combo?.label ?? "Record keys"
		setAccessibilityLabel(monitor != nil ? "Press the keys to record, or Escape to cancel" : "Keys, \(combo?.label ?? "none recorded")")
	}
}
