import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
	private let model: AppModel
	private let loadShortcuts: () async -> [String]
	private let allowAccessibility: () -> Void
	var barActions = BarActions()
	private var window: NSWindow?

	init(model: AppModel, loadShortcuts: @escaping () async -> [String], allowAccessibility: @escaping () -> Void) {
		self.model = model
		self.loadShortcuts = loadShortcuts
		self.allowAccessibility = allowAccessibility
	}

	/// Without a page the window stays on the one it shows.
	func show(_ page: SettingsPage? = nil) {
		if let page { model.requestedPage = page }
		let window = window ?? makeWindow()
		self.window = window
		Self.installMainMenu()
		NSApp.activate()
		window.makeKeyAndOrderFront(nil)
	}

	/// Dropping the window tears down its views, so an open teach sheet or key recorder can't outlive it.
	func windowWillClose(_ notification: Notification) {
		model.teachCapture = nil
		model.taughtLayoutID = nil
		window = nil
	}

	/// The top row of a page is part of the content, so in full screen the empty toolbar would only cover it.
	func window(_ window: NSWindow, willUseFullScreenPresentationOptions options: NSApplication.PresentationOptions = []) -> NSApplication.PresentationOptions {
		options.union(.autoHideToolbar)
	}

	private func makeWindow() -> NSWindow {
		let view = SettingsView(model: model).environment(\.loadShortcuts, loadShortcuts).environment(\.allowAccessibility, allowAccessibility)
			.environment(\.barActions, barActions)
		let window = Self.makeWindow(showing: view)
		window.delegate = self
		return window
	}

	static func makeWindow(showing view: some View) -> NSWindow {
		let window = NSWindow()
		window.title = "MacTweaks"
		window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
		window.titleVisibility = .hidden
		window.titlebarAppearsTransparent = true
		// Without items it covers nothing, but makes the title bar as high as the top row and puts the window buttons in its middle.
		window.toolbar = NSToolbar()
		window.toolbarStyle = .unified
		window.contentView = SettingsHostingView(rootView: view)
		window.setContentSize(SettingsView.defaultSize)
		window.isReleasedWhenClosed = false
		window.center()
		return window
	}

	/// A menu-bar app shows no main menu, but without one ⌘C, ⌘V, ⌘Z and ⌘W do nothing in its windows.
	static func installMainMenu() { if NSApp.mainMenu == nil { NSApp.mainMenu = makeMainMenu() } }

	private static func makeMainMenu() -> NSMenu {
		let app = NSMenu()
		app.addItem(withTitle: "Quit MacTweaks", action: #selector(AppDelegate.quitMacTweaks), keyEquivalent: "q")

		let edit = NSMenu(title: "Edit")
		edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
		edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
		edit.addItem(.separator())
		edit.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
		edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
		edit.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
		edit.addItem(withTitle: "Select all", action: #selector(NSText.selectAll), keyEquivalent: "a")

		let window = NSMenu(title: "Window")
		window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize), keyEquivalent: "m")
		window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")

		let main = NSMenu()
		for submenu in [app, edit, window] { main.addItem(withTitle: submenu.title, action: nil, keyEquivalent: "").submenu = submenu }
		return main
	}
}

/// Fills the whole window, also below the title bar.
private final class SettingsHostingView<Content: View>: NSHostingView<Content> {
	required init(rootView: Content) {
		super.init(rootView: rootView)
		safeAreaRegions = []
		// Only the smallest size comes from the content; the person chooses the rest.
		sizingOptions = .minSize
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("Not used from a nib") }

	// AppKit would take the clicks on the controls in the title bar for the start of a window drag.
	override var mouseDownCanMoveWindow: Bool { false }
}

private struct LoadShortcutsKey: EnvironmentKey { static let defaultValue: () async -> [String] = { [] } }
private struct BarActionsKey: EnvironmentKey { static let defaultValue = BarActions() }
private struct AllowAccessibilityKey: EnvironmentKey { static let defaultValue: () -> Void = {} }

extension EnvironmentValues {
	var barActions: BarActions {
		get { self[BarActionsKey.self] }
		set { self[BarActionsKey.self] = newValue }
	}

	/// Names of the person's Shortcuts.
	var loadShortcuts: () async -> [String] {
		get { self[LoadShortcutsKey.self] }
		set { self[LoadShortcutsKey.self] = newValue }
	}

	/// Opens the Accessibility list and the card that helps to add MacTweaks to it.
	var allowAccessibility: () -> Void {
		get { self[AllowAccessibilityKey.self] }
		set { self[AllowAccessibilityKey.self] = newValue }
	}
}
