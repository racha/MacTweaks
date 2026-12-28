import AppKit
import MacTweaksCore
import UniformTypeIdentifiers

private struct FileTooLarge: LocalizedError {
	var errorDescription: String? { "This file is too large to be a Pad layout." }
}

/// Modal alerts and file panels.
@MainActor
enum Dialogs {
	private static let layoutType = UTType(exportedAs: "app.mactweaks.pad-layout", conformingTo: .json)
	private static let oldLayoutType = UTType(filenameExtension: "holdpad")
	private static let oldBundleID = "app.holdpad.HoldPad"
	private static let quitTimeout = 3.0
	/// A copy with Bar on first takes its spaces out of the Dock.
	private static let lastTimeout = 15.0
	private static let shownActions = 10
	/// Far more than a layout with many taught shapes takes.
	private static let maxLayoutBytes = 5_000_000

	/// Asks to quit HoldPad, this app's earlier version, when it is open. False when MacTweaks should quit instead.
	static func resolveOldApp() -> Bool {
		let running = NSRunningApplication.runningApplications(withBundleIdentifier: oldBundleID)
		guard !running.isEmpty else { return true }

		return askToQuit(running, title: "HoldPad is still open", message: "MacTweaks replaces it, and both can't use the trackpad at once.", buttons: ("Quit HoldPad", "Quit MacTweaks"))
	}

	/// Asks to quit another copy of MacTweaks that is open, such as an older one beside a new download. False when this copy should quit instead.
	/// Two copies would both hold the pointer, run every action twice and change the Dock against each other.
	static func resolveOtherCopy() -> Bool {
		let others = Bundle.main.bundleIdentifier.map(NSRunningApplication.runningApplications)?.filter { $0 != .current } ?? []
		// A copy that was told to quit a moment ago, as during an update, may still be taking its spaces out of the Dock.
		wait(for: others, atMost: quitTimeout)
		guard !others.allSatisfy(\.isTerminated) else { return true }
		guard askToQuit(others, title: "MacTweaks is already open", message: "Another copy of it is running, and both can't use the trackpad at once.", buttons: ("Quit the other copy", "Cancel")) else { return false }

		// One that doesn't answer still has to go, or both would run after all.
		wait(for: others, atMost: lastTimeout)
		for app in others where !app.isTerminated { app.forceTerminate() }
		return true
	}

	/// True when the person chose to quit `apps`. They get a moment to do it.
	private static func askToQuit(_ apps: [NSRunningApplication], title: String, message: String, buttons: (quit: String, cancel: String)) -> Bool {
		NSApp.activate()
		let alert = NSAlert()
		alert.messageText = title
		alert.informativeText = message
		alert.addButton(withTitle: buttons.quit)
		alert.addButton(withTitle: buttons.cancel)
		guard alert.runModal() == .alertFirstButtonReturn else { return false }

		for app in apps { app.terminate() }
		wait(for: apps, atMost: quitTimeout)
		return true
	}

	private static func wait(for apps: [NSRunningApplication], atMost seconds: Double) {
		let deadline = Date.now + seconds
		// `isTerminated` only changes while the run loop runs.
		while .now < deadline, !apps.allSatisfy(\.isTerminated) { RunLoop.main.run(mode: .default, before: .now + 0.05) }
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

	/// Asks for a file and imports it.
	static func importLayout(into model: AppModel) -> Layout.ID? {
		choose([layoutType, oldLayoutType].compactMap { $0 }, message: "Choose a Pad layout").flatMap { importLayout(at: $0, into: model) }
	}

	/// The id of the layout that was added or replaced. Nil when cancelled or refused.
	static func importLayout(at url: URL, into model: AppModel) -> Layout.ID? {
		do {
			let layout = try LayoutFile.decode(readLayoutFile(at: url))
			return allows(layout) ? add(layout, to: model) : nil
		} catch {
			fail("The layout couldn't be imported", error)
			return nil
		}
	}

	/// Stops at the limit instead of asking for the size first, which would be the link's own size for a symbolic link.
	private static func readLayoutFile(at url: URL) throws -> Data {
		let file = try FileHandle(forReadingFrom: url)
		defer { try? file.close() }
		let data = try file.read(upToCount: maxLayoutBytes + 1) ?? Data()
		guard data.count <= maxLayoutBytes else { throw FileTooLarge() }

		return data
	}

	/// Asks first when a layout from a file does more than press keys. True when it may be added.
	private static func allows(_ layout: Layout) -> Bool {
		let actions = LayoutFile.farReaching(in: layout)
		guard !actions.isEmpty else { return true }

		let shown = actions.prefix(shownActions).map { "• \($0)" } + (actions.count > shownActions ? ["and \(actions.count - shownActions) more"] : [])
		let alert = NSAlert()
		alert.messageText = "This layout opens things or types for you"
		alert.informativeText = "Add it only if you trust where it comes from.\n\n" + shown.joined(separator: "\n")
		alert.addButton(withTitle: "Cancel")
		alert.addButton(withTitle: "Add layout")
		return alert.runModal() == .alertSecondButtonReturn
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
