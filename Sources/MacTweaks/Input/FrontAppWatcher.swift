import AppKit

/// Follows the front app. MacTweaks coming to the front doesn't count, so the last real app stays current.
final class FrontAppWatcher {
	private(set) var bundleID: String?
	var onChange: ((String?) -> Void)?

	private var observer: NSObjectProtocol?

	init() {
		if let app = NSWorkspace.shared.frontmostApplication, app != .current { bundleID = app.bundleIdentifier }
		let activation = NSWorkspace.didActivateApplicationNotification
		observer = NSWorkspace.shared.notificationCenter.addObserver(forName: activation, object: nil, queue: .main) { [weak self] notification in
			guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
			self?.activated(app)
		}
	}

	deinit { observer.map(NSWorkspace.shared.notificationCenter.removeObserver) }

	private func activated(_ app: NSRunningApplication) {
		guard app != .current, app.bundleIdentifier != bundleID else { return }

		bundleID = app.bundleIdentifier
		onChange?(bundleID)
	}
}
