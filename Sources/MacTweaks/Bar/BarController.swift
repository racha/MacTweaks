import AppKit
import MacTweaksCore
import Observation

/// Connects the settings, the space in the Dock, the widgets on it and their card.
@MainActor
final class BarController {
	/// An edit under way and the one that takes the tiles out can each wait for the Dock twice. Past this, the tiles stay for the next launch.
	private static let quitTimeout = 15.0

	private let model: AppModel
	private let openSettings: () -> Void
	private let space: DockSpace
	private let follower = DockFollower()
	private let tiles = TilePanel()
	private let card: CardPanel

	private var widgets: [WidgetKind: BarWidget] = [:]
	private var shown: [WidgetKind] = []
	private var running: Set<WidgetKind> = []
	/// Without what the follower sees.
	private var spaceStatus = DockSpaceStatus()
	private var areTilesMissing = false
	private var dockPhase = DockReveal.Phase.hidden
	/// Also while it slides.
	private var isDockShown = false
	private var isStarted = false
	private var isQuitting = false
	/// The widget whose card was open when the mouse went down on it.
	private var pressedWithCard: WidgetKind?
	private var canFollow = false
	private var activity: (options: ProcessInfo.ActivityOptions, token: NSObjectProtocol)?
	private var finishQuit: (() -> Void)?

	/// Touches nothing until `start`.
	init(model: AppModel, openSettings: @escaping () -> Void) {
		self.model = model
		self.openSettings = openSettings
		space = DockSpace(folder: model.supportFolder)
		card = CardPanel(tilePanel: tiles.panel)

		space.onStatus = { [weak self] status in MainActor.assumeIsolated {
			self?.spaceStatus = status
			if status.isEditing { self?.follower.editStarted() }
			self?.statusChanged()
		} }
		follower.onChange = { [weak self] phase, geometry in MainActor.assumeIsolated { self?.dockChanged(phase, geometry) } }
		follower.onMissing = { [weak self] areMissing in MainActor.assumeIsolated {
			self?.areTilesMissing = areMissing
			self?.statusChanged()
		} }
		card.widgetArea = { [weak self] in self?.tiles.area(of: $0) }
		card.onClose = { [weak self] in self?.updateRunning() }
		tiles.onPress = { [weak self] in self?.pressed($0) }
		tiles.onClick = { [weak self] in self?.clicked($0) }
		tiles.onControl = { [weak self] in self?.used($1, on: $0) }
		tiles.onHold = { [weak self] in self?.held($0) }
		tiles.menu = { [weak self] in self?.menu(for: $0) }
	}

	func start() {
		isStarted = true
		let (space, center) = (space, NSWorkspace.shared.notificationCenter)
		center.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main) { _ in space.sessionIsEnding() }
		followModel()
	}

	/// Leaves the tiles in the Dock, where the next launch finds them.
	func stop() {
		guard isStarted else { return }

		isQuitting = true
		// Nothing may restart the Dock from here on: macOS may be logging out.
		space.sessionIsEnding()
		putAway()
	}

	/// Takes the tiles out of the Dock first, for our own Quit. Waits for that, but not forever.
	func quit(then finish: @escaping () -> Void) {
		guard !isQuitting else { return }

		let (hasTiles, isEditing) = (model.barStatus.hasTiles, model.barStatus.isEditing)
		guard isStarted, hasTiles || isEditing else { return finish() }

		isQuitting = true
		putAway()
		finishQuit = finish
		space.remove { [weak self] in self?.tilesAreGone() }
		DispatchQueue.main.asyncAfter(deadline: .now() + Self.quitTimeout) { [weak self] in self?.tilesAreGone() }
	}

	private func tilesAreGone() {
		finishQuit?()
		finishQuit = nil
	}

	/// Also "Try again": puts the wanted tiles back in one place.
	func repair() { space.retry(evenIfRight: model.barStatus.problem == .notShown) }

	func removeSpaces() {
		model.editBar { $0.setEnabled(false) }
		space.remove {}
	}

	func removeBlankSpaces() {
		model.editBar { $0.setEnabled(false) }
		space.removeBlankSpaces()
	}

	func showBackup() { NSWorkspace.shared.activateFileViewerSelecting([space.backupURL]) }

	// MARK: Settings

	private func followModel() {
		withObservationTracking {
			_ = (model.config.bar, model.accessibilityGranted)
		} onChange: { [weak self] in
			// Called before the change lands, so read it on the next turn.
			Task { @MainActor in self?.followModel() }
		}
		guard !isQuitting else { return }

		let bar = model.config.bar
		show(bar.enabled ? bar.widgets : [])
		space.want(bar.enabled ? bar.usedTiles : 0, isTrusted: model.accessibilityGranted)
		followDock()
	}

	private func show(_ kinds: [WidgetKind]) {
		guard kinds != shown else { return }

		shown = kinds
		if let open = card.kind, !kinds.contains(open) { card.close() }
		for kind in kinds where widgets[kind] == nil { widgets[kind] = BarWidgets.type(of: kind).init(folder: model.supportFolder) }
		updateRunning()
		widgets = widgets.filter { kinds.contains($0.key) }
		tiles.show(kinds.compactMap { widgets[$0] })
	}

	private func putAway() {
		show([])
		follower.follow([], othersCount: 0)
	}

	private func updateRunning() {
		for (kind, widget) in widgets {
			let isNeeded = shown.contains(kind) && (kind.runsHidden || isDockShown || card.kind == kind)
			guard isNeeded != running.contains(kind) else { continue }

			if isNeeded {
				running.insert(kind)
				widget.start()
			} else {
				running.remove(kind)
				widget.stop()
			}
		}
	}

	// MARK: Dock

	private func statusChanged() {
		let status = spaceStatus.seen(areMissing: areTilesMissing && !model.needsMoving)
		if model.barStatus != status { model.barStatus = status }
		if !isQuitting { followDock() }
	}

	private func followDock() {
		let status = model.barStatus
		let canFollow = model.config.bar.enabled && model.accessibilityGranted && status.found.isIntact && status.hasTiles && status.problem != .sideDock
		follower.follow(canFollow ? status.found.indexes : [], othersCount: status.othersCount)
		self.canFollow = canFollow
		stayAwake()
	}

	/// Without this, macOS slows the timers of an app that is not in front, and widgets come after the Dock. Exact timers cost more, so only while the Dock is open.
	private func stayAwake() {
		let options: ProcessInfo.ActivityOptions? = !canFollow ? nil : isDockShown ? [.userInitiatedAllowingIdleSystemSleep, .latencyCritical] : .userInitiatedAllowingIdleSystemSleep
		guard options != activity?.options else { return }

		let old = activity
		activity = options.map { ($0, ProcessInfo.processInfo.beginActivity(options: $0, reason: "Following the Dock")) }
		if let old { ProcessInfo.processInfo.endActivity(old.token) }
	}

	private func dockChanged(_ phase: DockReveal.Phase, _ geometry: DockGeometry?) {
		// Widgets start as soon as the Dock moves, so what they show is up to date when it arrives.
		let isOpen = phase != .hidden
		if isDockShown != isOpen {
			isDockShown = isOpen
			updateRunning()
			stayAwake()
		}
		tiles.dockChanged(phase, geometry)
		if dockPhase == .shown, phase != .shown { card.dockIsHiding() }
		dockPhase = phase
	}

	// MARK: Clicks

	private func pressed(_ kind: WidgetKind) {
		pressedWithCard = card.kind == kind ? kind : nil
		if pressedWithCard == nil { card.close() }
	}

	private func clicked(_ kind: WidgetKind) {
		guard let widget = widgets[kind] else { return }

		let hadCard = pressedWithCard == kind
		card.close()
		if !widget.clickOpensCard { return widget.click() }
		if !hadCard { open(kind) }
	}

	/// Leaves the widget's own card open, which shows what the button changed.
	private func used(_ control: TileControl, on kind: WidgetKind) {
		control.action()
		if control.opensCard, card.kind != kind { open(kind) }
	}

	private func held(_ kind: WidgetKind) { if card.kind == kind { card.close() } else { open(kind) } }

	private func open(_ kind: WidgetKind) {
		guard let widget = widgets[kind], let frame = tiles.frame(of: kind) else { return }

		card.open(widget, above: frame)
		updateRunning()
	}

	private func menu(for kind: WidgetKind) -> NSMenu {
		// By now the Dock may have hidden, so the place is kept from here.
		let frame = tiles.frame(of: kind)
		card.close()
		let menu = NSMenu()
		menu.addItem(ActionItem("Open") { [weak self] in
			guard let self, let widget = widgets[kind], let frame else { return }

			card.open(widget, above: frame)
			updateRunning()
		})
		menu.addItem(ActionItem("Remove from Bar") { [model] in model.editBar { $0.remove(kind) } })
		menu.addItem(.separator())
		menu.addItem(ActionItem("Bar settings…", action: openSettings))
		return menu
	}
}

private final class ActionItem: NSMenuItem {
	private let run: () -> Void

	init(_ title: String, action: @escaping () -> Void) {
		run = action
		super.init(title: title, action: #selector(runAction), keyEquivalent: "")
		target = self
	}

	required init(coder: NSCoder) { fatalError("Not used") }

	@objc private func runAction() { run() }
}
