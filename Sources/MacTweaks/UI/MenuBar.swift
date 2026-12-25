import AppKit
import MacTweaksCore

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
	private let model: AppModel
	private let openSettings: (SettingsPage?) -> Void
	private let item = makeItem()

	init(model: AppModel, openSettings: @escaping (SettingsPage?) -> Void) {
		self.model = model
		self.openSettings = openSettings
		super.init()

		let menu = NSMenu()
		menu.autoenablesItems = false
		menu.delegate = self
		item.menu = menu
		item.button?.image = Self.glyph
	}

	/// A full menu bar hides its leftmost items behind the notch, and macOS adds new items at the left.
	/// This key is AppKit's own and undocumented: it holds the distance from the right end, and ⌘-dragging updates it.
	/// So it is only written while it is missing. If a macOS update ignores it, the item just starts at the left again.
	private static func makeItem() -> NSStatusItem {
		let name = "MacTweaks"
		let positionKey = "NSStatusItem Preferred Position \(name)"
		if UserDefaults.standard.object(forKey: positionKey) == nil { UserDefaults.standard.set(1, forKey: positionKey) }

		let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
		item.autosaveName = name
		item.isVisible = true
		return item
	}

	/// An m drawn by a finger, which rests at the end of the right leg. Leg edges sit on whole points to stay sharp at 1x.
	static let glyph: NSImage = {
		let image = NSImage(size: CGSize(width: 18, height: 18), flipped: false) { _ in
			let line = NSBezierPath()
			line.lineWidth = 2
			line.lineCapStyle = .round
			line.lineJoinStyle = .round
			line.move(to: CGPoint(x: 3, y: 3))
			line.appendArc(withCenter: CGPoint(x: 6, y: 12), radius: 3, startAngle: 180, endAngle: 0, clockwise: true)
			line.line(to: CGPoint(x: 9, y: 7))
			line.line(to: CGPoint(x: 9, y: 12))
			line.appendArc(withCenter: CGPoint(x: 12, y: 12), radius: 3, startAngle: 180, endAngle: 0, clockwise: true)
			line.line(to: CGPoint(x: 15, y: 4))
			line.stroke()
			NSBezierPath(ovalIn: CGRect(x: 12.5, y: 1.5, width: 5, height: 5)).fill()
			return true
		}
		image.isTemplate = true
		image.accessibilityDescription = "MacTweaks"
		return image
	}()

	func menuNeedsUpdate(_ menu: NSMenu) { Self.fill(menu, model: model, target: self) }

	static func fill(_ menu: NSMenu, model: AppModel, target: MenuBarController?) {
		menu.removeAllItems()

		let toggle = menu.addItem(withTitle: "Use Pad", action: #selector(toggleEnabled), keyEquivalent: "")
		toggle.target = target
		toggle.state = model.config.enabled ? .on : .off

		let barToggle = menu.addItem(withTitle: "Use Bar", action: #selector(toggleBar), keyEquivalent: "")
		barToggle.target = target
		barToggle.state = model.config.bar.enabled ? .on : .off

		let problem = problem(in: model)
		let state = menu.addItem(withTitle: problem ?? stateLine(for: model), action: problem == nil ? nil : #selector(showProblem), keyEquivalent: "")
		state.target = target
		state.isEnabled = problem != nil
		if problem != nil { state.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: "Problem") }

		menu.addItem(withTitle: "Layout: \(model.activeLayoutName)", action: nil, keyEquivalent: "").isEnabled = false
		menu.addItem(.separator())
		menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = target
		menu.addItem(.separator())
		menu.addItem(withTitle: "Quit MacTweaks", action: #selector(AppDelegate.quitMacTweaks), keyEquivalent: "q")
	}

	static func problem(in model: AppModel) -> String? { padProblem(in: model) ?? barProblem(in: model) ?? (model.saveError == nil ? nil : "Changes aren't saved") }

	static func padProblem(in model: AppModel) -> String? {
		if !model.multitouchAvailable { return "This macOS version isn't supported" }
		if !model.accessibilityGranted { return "Needs Accessibility" }
		return model.trackpadFound ? nil : "No trackpad found"
	}

	/// Also while Bar is off, when its spaces are still in the Dock.
	static func barProblem(in model: AppModel) -> String? {
		if model.config.bar.enabled, !model.accessibilityGranted { return "Needs Accessibility" }
		return model.barStatus.problem.map { "Bar: \($0.title)" }
	}

	private static func stateLine(for model: AppModel) -> String {
		model.config.enabled ? "Hold \(model.config.activationKey.label) to use the pad" : "Off"
	}

	@objc private func toggleEnabled() { model.config.enabled.toggle() }

	/// The first time, the Bar page says what will happen to the Dock.
	@objc private func toggleBar() {
		if !model.config.bar.enabled, !model.barStatus.hasBackup { return openSettings(.bar) }

		model.editBar { $0.setEnabled(!$0.applied.enabled) }
	}

	@objc private func showSettings() { openSettings(nil) }

	/// The page of the problem the menu names.
	@objc private func showProblem() { openSettings(Self.padProblem(in: model) != nil ? .pad : Self.barProblem(in: model) != nil ? .bar : .general) }
}
