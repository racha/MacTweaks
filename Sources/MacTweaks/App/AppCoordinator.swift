import AppKit
import MacTweaksCore
import Observation

/// Connects the model, the engine, the input layer, the actions and the interface.
@MainActor
final class AppCoordinator {
	private static let checkInterval = 1.0

	let engine: PadEngine
	let freezer = PointerFreezer()
	let hud: HUDController

	private let model: AppModel
	private let performer = ActionPerformer()
	private let source = MultitouchSource()
	private let frontApp = FrontAppWatcher()
	private let tap: EventTap
	private let accessHelper: AccessHelper
	private let settings: SettingsWindowController
	private let bar: BarController
	private var menuBar: MenuBarController?
	private var inputCheck: Timer?
	private var hapticStrength: Int

	/// `wrap` lets the simulator record or replace what the engine asks for.
	init(model: AppModel, wrap: (ActionPerformer) -> ActionPerforming = { $0 }) {
		self.model = model
		hapticStrength = model.config.hapticStrength
		engine = PadEngine(performer: wrap(performer), pointer: freezer)
		hud = HUDController(model: model)
		tap = EventTap(activationKey: model.config.activationKey)
		accessHelper = AccessHelper(model: model)
		let settings = SettingsWindowController(model: model, loadShortcuts: ActionPerformer.availableShortcuts, allowAccessibility: accessHelper.open)
		self.settings = settings
		let bar = BarController(model: model) { settings.show(.bar) }
		self.bar = bar
		settings.barActions = BarActions(repair: bar.repair, removeSpaces: bar.removeSpaces, removeBlankSpaces: bar.removeBlankSpaces, showBackup: bar.showBackup)

		engine.onStateChange = { [weak self] in self?.show($0) }
		frontApp.onChange = { [weak self] _ in self?.updateLayout() }
		performer.haptics.setStrength(hapticStrength)
		connectInput()
		followModel()
	}

	/// Adds the menu bar item and starts reading the trackpad, now or as soon as Accessibility is granted.
	func launch(atLogin: Bool) {
		menuBar = MenuBarController(model: model) { [settings] in settings.show($0) }
		checkInput()
		bar.start()
		// Runs on after the grant too: macOS doesn't always say when it is taken away, and a tap without it can stall all input.
		let timer = Timer(timeInterval: Self.checkInterval, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.checkInput() } }
		timer.tolerance = Self.checkInterval / 4
		RunLoop.main.add(timer, forMode: .common)
		inputCheck = timer

		if !atLogin || !model.accessibilityGranted { settings.show() }
		if let issue = model.loadIssue { Dialogs.present(issue) }
	}

	func showSettings() { settings.show() }

	/// For our own Quit: takes the widgets' spaces out of the Dock first. Every other end leaves them for the next launch.
	func prepareToQuit(then finish: @escaping () -> Void) { bar.quit(then: finish) }

	/// Returns once nothing MacTweaks did to the keyboard or the pointer is left.
	func quit() {
		inputCheck?.invalidate()
		bar.stop()
		engine.keyChanged(held: false)
		tap.stop()
		source.stop()
		performer.releaseHeldKeys()
		performer.haptics.close()
		freezer.setFrozen(false)
		model.saveNow()
	}

	func flagsChanged(to rawFlags: UInt64) { engine.keyChanged(held: model.config.holdsPad(rawFlags: rawFlags, hasTrackpad: model.trackpadFound)) }

	// MARK: Input

	private func connectInput() {
		source.onFrame = engine.touches
		source.onDevicesChanged = { [model] in model.trackpadFound = $0 > 0 }
		tap.onFlagsChanged = { [weak self] in self?.flagsChanged(to: $0) }
		tap.onMouseDown = engine.mouseDown
		tap.onMouseUp = engine.mouseUp
		tap.isFrozen = { [freezer] in freezer.isFrozen }
		tap.onDisabled = { [weak self] in
			self?.engine.keyChanged(held: false)
			self?.checkInput()
		}
	}

	private func checkInput() {
		if tap.isRunning, AXIsProcessTrusted() { return }

		engine.keyChanged(held: false)
		tap.stop()
		// Lets go of a ⌘ that was still down when the grant was taken away.
		if AXIsProcessTrusted() { performer.releaseHeldKeys() }
		let isGranted = tap.start()
		if isGranted { source.start() } else { source.stop() }
		if model.accessibilityGranted != isGranted { model.accessibilityGranted = isGranted }
	}

	// MARK: Model

	private func followModel() {
		withObservationTracking {
			_ = (model.config, model.teachCapture, model.taughtLayoutID, model.trackpadFound)
		} onChange: { [weak self] in
			// Called before the change lands, so read it on the next turn.
			Task { @MainActor in self?.followModel() }
		}

		let config = model.config
		// A trackpad that comes back is used from the next press of the key.
		if !config.enabled || !model.trackpadFound || config.activationKey != tap.activationKey { engine.keyChanged(held: false) }
		if config.activationKey != tap.activationKey { tap.activationKey = config.activationKey }
		engine.hapticsEnabled = config.haptics
		engine.hapticSpacing = config.hapticSpacing
		performer.playsVolumeSound = config.volumeSound
		if config.hapticStrength != hapticStrength {
			hapticStrength = config.hapticStrength
			performer.haptics.setStrength(hapticStrength)
			if config.haptics { performer.haptics.playSample() }
		}
		engine.strokeCapture = model.teachCapture
		updateLayout()
		// The engine reports changes of its own state only, not an edited layout or another indicator mode.
		show(engine.state)
	}

	private func updateLayout() {
		let config = model.config
		let taught = model.teachCapture == nil ? nil : config.layouts.first { $0.id == model.taughtLayoutID }
		let layout = taught ?? config.layout(forFrontApp: frontApp.bundleID)
		if layout != engine.layout { engine.layout = layout }
	}

	private func show(_ state: PadState) {
		let last = model.padState
		if state.held, !last.held { performer.haptics.keyPressed() }
		if state.finger != nil, last.finger == nil { performer.haptics.touchBegan() }
		model.padState = state
		if model.activeLayoutName != state.layoutName { model.activeLayoutName = state.layoutName }
		// The teach sheet draws the stroke itself.
		if model.teachCapture == nil { hud.update(state, layout: engine.activeLayout) } else { hud.hide() }
	}
}
