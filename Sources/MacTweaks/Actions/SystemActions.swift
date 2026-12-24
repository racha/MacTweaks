import AppKit

func beep() { DispatchQueue.main.async { NSSound.beep() } }

/// Runs command-line tools without a shell.
enum Tool {
	static let shortcuts = "/usr/bin/shortcuts"

	/// `completion` runs on the main thread, with true for exit code 0.
	static func run(_ path: String, _ arguments: [String], completion: @escaping (Bool) -> Void) {
		let process = make(path, arguments)
		process.standardOutput = FileHandle.nullDevice
		process.terminationHandler = { process in
			let succeeded = process.terminationStatus == 0
			DispatchQueue.main.async { completion(succeeded) }
		}
		do { try process.run() } catch { DispatchQueue.main.async { completion(false) } }
	}

	/// Blocks until the tool is done. Nil when it failed.
	static func output(of path: String, _ arguments: [String]) -> String? {
		let process = make(path, arguments)
		let pipe = Pipe()
		process.standardOutput = pipe
		guard (try? process.run()) != nil, let data = try? pipe.fileHandleForReading.readToEnd() ?? Data() else { return nil }

		process.waitUntilExit()
		return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
	}

	private static func make(_ path: String, _ arguments: [String]) -> Process {
		let process = Process()
		process.executableURL = URL(fileURLWithPath: path)
		process.arguments = arguments
		// `shortcuts run` waits for input forever when it inherits an open stdin.
		process.standardInput = FileHandle.nullDevice
		process.standardError = FileHandle.nullDevice
		return process
	}
}

/// Opens things through LaunchServices. A failure beeps.
enum SystemActions {
	private static let missionControlApp = URL(fileURLWithPath: "/System/Applications/Mission Control.app")

	static func openMissionControl(arguments: [String]) {
		let configuration = NSWorkspace.OpenConfiguration()
		configuration.arguments = arguments
		launch(missionControlApp, configuration)
	}

	static func openApp(bundleID: String) {
		guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return beep() }

		launch(url, NSWorkspace.OpenConfiguration())
	}

	static func openPath(_ path: String, folder: Bool) {
		let path = (path as NSString).expandingTildeInPath
		var isDirectory: ObjCBool = false
		// A document can be a folder on disk (.pages, .app), so only the folder action checks the kind.
		guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), !folder || isDirectory.boolValue else { return beep() }

		open(URL(fileURLWithPath: path))
	}

	static func openLink(_ text: String) {
		guard let url = linkURL(from: text) else { return beep() }

		open(url)
	}

	/// Nil when the text is not a link MacTweaks may open. Files have their own action.
	static func linkURL(from text: String) -> URL? {
		let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
		if let url = URL(string: text), let scheme = url.scheme?.lowercased() {
			if scheme == "file" { return nil }
			if ["http", "https"].contains(scheme) { return url.host() == nil ? nil : url }
			if scheme == "mailto" || NSWorkspace.shared.urlForApplication(toOpen: url) != nil { return url }
			if text.contains("://") { return nil }
		}

		// What is left has no scheme, or only looks like it has one, as "localhost:3000" does.
		guard let url = URL(string: "https://" + text), url.host()?.isEmpty == false else { return nil }

		return url
	}

	private static func launch(_ app: URL, _ configuration: NSWorkspace.OpenConfiguration) {
		NSWorkspace.shared.openApplication(at: app, configuration: configuration) { _, error in if error != nil { beep() } }
	}

	private static func open(_ url: URL) {
		NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration()) { _, error in if error != nil { beep() } }
	}
}
