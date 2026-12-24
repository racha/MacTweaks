import AppKit
import MacTweaksCore
import UniformTypeIdentifiers

/// Modal alerts and file panels.
@MainActor
enum Dialogs {
	private static let layoutType = UTType(exportedAs: "app.mactweaks.pad-layout", conformingTo: .json)
	private static let oldLayoutType = UTType(filenameExtension: "holdpad")
	private static let oldBundleID = "app.holdpad.HoldPad"
	private static let quitTimeout = 3.0

	/// Asks to quit HoldPad, this app's earlier version, when it is open. False when MacTweaks should quit instead.
	static func resolveOldApp() -> Bool {
		let running = NSRunningApplication.runningApplications(withBundleIdentifier: oldBundleID)
		guard !running.isEmpty else { return true }

		NSApp.activate()
		let alert = NSAlert()
		alert.messageText = "HoldPad is still open"
		alert.informativeText = "MacTweaks replaces it, and both can't use the trackpad at once."
		alert.addButton(withTitle: "Quit HoldPad")
		alert.addButton(withTitle: "Quit MacTweaks")
		guard alert.runModal() == .alertFirstButtonReturn else { return false }

		for app in running { app.terminate() }
		let deadline = Date.now + quitTimeout
		// `isTerminated` only changes while the run loop runs.
		while .now < deadline, !running.allSatisfy(\.isTerminated) { RunLoop.main.run(mode: .default, before: .now + 0.05) }
		return true
	}

	/// Shows once why the saved settings were not used. Call at launch with `model.loadIssue`.
	static func present(_ issue: ConfigStore.LoadIssue) {
		NSApp.activate()
		let alert = NSAlert()
		alert.messageText = "MacTweaks couldn't read your settings"
		switch issue {
		case .movedAside(let url):
			alert.informativeText = "MacTweaks started with its default settings. Your old settings file is still there, renamed to \(url.lastPathComponent)."
			alert.addButton(withTitle: "OK")
			alert.addButton(withTitle: "Show in Finder")
			if alert.runModal() == .alertSecondButtonReturn { NSWorkspace.shared.activateFileViewerSelecting([url]) }
		case .couldNotMoveAside:
			alert.informativeText = "MacTweaks started with its default settings. It couldn't move the old settings file, so new changes may not be saved."
			alert.runModal()
		case .couldNotCopyOldSettings:
			alert.informativeText = "MacTweaks started with its default settings. It couldn't copy your HoldPad settings, which are still in place."
			alert.runModal()
		}
	}

	static func confirm(_ title: String, _ message: String, button: String) -> Bool {
		let alert = NSAlert()
		alert.messageText = title
		alert.informativeText = message
		alert.addButton(withTitle: button).hasDestructiveAction = true
		alert.addButton(withTitle: "Cancel")
		return alert.runModal() == .alertFirstButtonReturn
	}

	static func chooseApp() -> URL? {
		choose([.application], message: "Choose an app", in: URL(filePath: "/Applications"))
	}

	static func chooseFile() -> URL? { choose([.item], message: "Choose a file") }

	static func chooseFolder() -> URL? { choose([.folder], message: "Choose a folder") }

	static func export(_ layout: Layout) {
		let panel = NSSavePanel()
		panel.allowedContentTypes = [layoutType]
		panel.nameFieldStringValue = layout.name
		guard panel.runModal() == .OK, let url = panel.url else { return }

		do {
			try LayoutFile.encode(layout).write(to: url, options: .atomic)
		} catch {
			fail("The layout couldn't be exported", error)
		}
	}

	/// The id of the layout that was added or replaced. Nil when cancelled or refused.
	static func importLayout(into model: AppModel) -> Layout.ID? {
		guard let url = choose([layoutType, oldLayoutType].compactMap { $0 }, message: "Choose a Pad layout") else { return nil }

		do {
			return add(try LayoutFile.decode(Data(contentsOf: url)), to: model)
		} catch {
			fail("The layout couldn't be imported", error)
			return nil
		}
	}

	/// Asks before replacing the layout of the same app.
	static func add(_ layout: Layout, to model: AppModel) -> Layout.ID? {
		if model.addLayout(layout) { return layout.id }

		let title = layout.bundleID == nil ? "Replace the Everything layout?" : "Replace the \(layout.name) layout?"
		guard confirm(title, "Its buttons, sliders and shapes will be replaced. This can't be undone.", button: "Replace") else { return nil }

		var replacement = layout
		if layout.bundleID == nil { replacement.name = model.config.layouts[0].name }
		model.replaceLayout(with: replacement)
		return model.layout(forBundleID: layout.bundleID)?.id
	}

	private static func choose(_ types: [UTType], message: String, in directory: URL? = nil) -> URL? {
		let panel = NSOpenPanel()
		panel.allowedContentTypes = types
		panel.canChooseDirectories = types == [.folder]
		panel.canChooseFiles = types != [.folder]
		panel.message = message
		if let directory { panel.directoryURL = directory }
		return panel.runModal() == .OK ? panel.url : nil
	}

	private static func fail(_ title: String, _ error: Error) {
		let alert = NSAlert()
		alert.alertStyle = .warning
		alert.messageText = title
		alert.informativeText = error.localizedDescription
		alert.runModal()
	}
}
