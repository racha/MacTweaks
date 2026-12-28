import ApplicationServices
import CMultitouch
import Foundation
import MacTweaksCore
import Observation

@MainActor
@Observable
final class AppModel {
	private static let saveDelay = Duration.seconds(0.5)

	var config: Config { didSet { if config != oldValue { scheduleSave() } } }
	var padState = PadState()
	var accessibilityGranted = AXIsProcessTrusted()
	var trackpadFound = false
	var multitouchAvailable = CMTAvailable()
	var activeLayoutName: String
	var teachCapture: (([CGPoint]) -> Void)?
	var taughtLayoutID: Layout.ID?
	var barStatus = DockSpaceStatus()
	/// macOS runs a downloaded copy that was never moved from a temporary place. That place is gone after a restart, and with it what was allowed or set up for it.
	var needsMoving = Bundle.main.bundlePath.contains("/AppTranslocation/")
	/// Widgets that wait for "Apply changes". Not saved.
	private(set) var barDraft: [WidgetKind]?
	/// The settings window goes there and sets it back to nil.
	var requestedPage: SettingsPage?
	/// The Pad page selects it, and the settings window sets it back to nil.
	var requestedLayout: Layout.ID?

	/// Set when the saved settings could not be read and defaults were loaded instead.
	private(set) var loadIssue: ConfigStore.LoadIssue?
	private(set) var saveError: String?

	var supportFolder: URL { store.folder }
	/// The widgets that Settings shows.
	var shownBar: BarConfig { BarEdit(applied: config.bar, draft: barDraft).shown }

	@ObservationIgnored private let store: ConfigStore
	@ObservationIgnored private var hasUnsavedChanges = false
	@ObservationIgnored private var pendingSave: Task<Void, Never>?

	private nonisolated static let savedStore = ConfigStore(
		url: .applicationSupportDirectory.appending(path: "MacTweaks/config.json"),
		oldURL: .applicationSupportDirectory.appending(path: "HoldPad/config.json")
	)

	init(store: ConfigStore = savedStore) {
		let (config, issue) = store.loadReportingIssue()
		self.store = store
		self.config = config
		loadIssue = issue
		activeLayoutName = config.layouts[0].name
	}

	/// The layout made for exactly this app; nil means Everything.
	func layout(forBundleID bundleID: String?) -> Layout? { config.layouts.first { $0.bundleID == bundleID } }

	/// False when that app already has a layout. Ask first, then call `replaceLayout`.
	@discardableResult
	func addLayout(_ layout: Layout) -> Bool {
		guard self.layout(forBundleID: layout.bundleID) == nil else { return false }

		config.layouts.append(layout)
		return true
	}

	/// Replaces the layout for the same app. The existing id stays, so a selection in the UI survives.
	func replaceLayout(with layout: Layout) {
		guard let existing = self.layout(forBundleID: layout.bundleID) else { return }

		var replacement = layout
		replacement.id = existing.id
		updateLayout(replacement)
	}

	/// Matches by id. A layout never changes which app it belongs to.
	func updateLayout(_ layout: Layout) {
		guard let index = config.layouts.firstIndex(where: { $0.id == layout.id }) else { return }

		var updated = layout
		updated.bundleID = config.layouts[index].bundleID
		config.layouts[index] = updated
	}

	/// The Everything layout can't be removed.
	func removeLayout(id: Layout.ID) { config.layouts.removeAll { $0.id == id && $0.bundleID != nil } }

	/// Writes the config at most once, because every change of it reaches the Dock.
	func editBar(_ change: (inout BarEdit) -> Void) {
		var edit = BarEdit(applied: config.bar, draft: barDraft)
		change(&edit)
		if barDraft != edit.draft { barDraft = edit.draft }
		if config.bar != edit.applied { config.bar = edit.applied }
	}

	func saveNow() {
		pendingSave?.cancel()
		guard hasUnsavedChanges else { return }

		do {
			try store.save(config)
			hasUnsavedChanges = false
			saveError = nil
		} catch {
			saveError = error.localizedDescription
		}
	}

	private func scheduleSave() {
		hasUnsavedChanges = true
		pendingSave?.cancel()
		pendingSave = Task { [weak self] in
			do { try await Task.sleep(for: Self.saveDelay) } catch { return }
			self?.saveNow()
		}
	}
}
