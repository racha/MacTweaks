import AppKit
import MacTweaksCore
import SwiftUI

@MainActor
final class HUDController {
	private static let fadeDuration = 0.15
	private static let resultLinger = Duration.seconds(0.8)
	private static let touchLinger = Duration.seconds(0.4)
	private static let wholePadDelay = Duration.seconds(0.2)

	private(set) var isShown = false

	private let model: AppModel
	private let panel = HUDPanel()
	private let hosting = NSHostingView(rootView: HUDView(content: .result(.noMatch)))

	private var layout = Layout.everything
	private var state = PadState()
	private var lingeringResult: StrokeResult?
	/// The last button or slider touch, kept briefly so a quick tap can be read.
	private var lingeringTouch: HUDContent?
	private var wholePadDue = false
	private var lingerTimer: Task<Void, Never>?
	private var wholePadTimer: Task<Void, Never>?
	private var screenFrame: CGRect?
	private var pointer = CGPoint.zero

	init(model: AppModel) {
		self.model = model
		panel.surface.content.addSubview(hosting)
	}

	func update(_ state: PadState, layout: Layout) {
		let (previous, previousLayout) = (self.state, self.layout)
		self.state = state
		self.layout = layout

		if state.held != previous.held { heldChanged() }
		if state.finger != nil { endLinger() }
		if let result = state.result, result != previous.result {
			lingeringResult = result
			endLinger(after: Self.resultLinger)
		} else if state.held, state.finger == nil, previous.zone != .draw, let touch = HUDContent(touch: previous, layout: previousLayout) {
			lingeringTouch = touch
			endLinger(after: Self.touchLinger)
		}
		refresh()
	}

	func hide() {
		state = PadState()
		heldChanged()
		endLinger()
		fadeOut()
	}

	private var content: HUDContent? {
		switch model.config.indicatorMode {
		case .none: return nil
		case .indicator:
			if let lingeringResult { return .result(lingeringResult) }
			return state.held ? HUDContent(touch: state, layout: layout) ?? lingeringTouch : nil
		case .wholePad:
			guard wholePadDue || lingeringResult != nil else { return nil }

			var shown = state
			shown.result = lingeringResult
			if lingeringResult != nil { shown.stroke = [] }
			return .wholePad(layout, shown)
		}
	}

	private func heldChanged() {
		wholePadDue = false
		lingeringTouch = nil
		wholePadTimer?.cancel()
		guard state.held else { return }

		wholePadTimer = after(Self.wholePadDelay) { $0.wholePadDue = true }
	}

	private func endLinger(after delay: Duration) {
		lingerTimer?.cancel()
		lingerTimer = after(delay) { $0.endLinger() }
	}

	private func endLinger() {
		lingerTimer?.cancel()
		lingeringResult = nil
		lingeringTouch = nil
	}

	private func after(_ delay: Duration, _ change: @escaping @MainActor (HUDController) -> Void) -> Task<Void, Never> {
		Task { [weak self] in
			do { try await Task.sleep(for: delay) } catch { return }
			guard let self else { return }

			change(self)
			refresh()
		}
	}

	private func refresh() {
		guard let content else { return fadeOut() }

		panel.surface.apply(model.config.style)
		hosting.rootView = HUDView(content: content)
		let size = hosting.fittingSize
		if !isShown || size != panel.frame.size { place(size) }
		if !isShown { fadeIn() }
	}

	private func place(_ size: CGSize) {
		// The pointer holds still while the key is down, but an external display change must not move a visible HUD.
		if !isShown { pointer = NSEvent.mouseLocation }
		guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) }) ?? .main else { return }

		// Still fading out on another screen: disappear there first, so it never slides across.
		if screenFrame != screen.frame { setAlpha(0, duration: 0) }
		screenFrame = screen.frame
		let origin = HUDPlacement.origin(for: size, placement: model.config.indicatorPlacement, pointer: pointer, in: screen.visibleFrame)
		panel.setFrame(CGRect(origin: origin, size: size), display: true)
		hosting.frame = CGRect(origin: .zero, size: size)
		panel.invalidateShadow()
	}

	private func fadeIn() {
		isShown = true
		panel.orderFrontRegardless()
		setAlpha(1, duration: Self.fadeDuration)
	}

	private func fadeOut() {
		guard isShown else { return }

		isShown = false
		setAlpha(0, duration: Self.fadeDuration) { [weak self] in
			guard let self, !isShown else { return }
			panel.orderOut(nil)
		}
	}

	private func setAlpha(_ alpha: Double, duration: Double, then completion: @escaping @MainActor () -> Void = {}) {
		NSAnimationContext.runAnimationGroup { context in
			context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : duration
			panel.animator().alphaValue = alpha
		} completionHandler: {
			MainActor.assumeIsolated(completion)
		}
	}
}

enum HUDPlacement {
	private static let bottomMargin = 80.0
	private static let pointerOffset = 24.0

	static func origin(for size: CGSize, placement: IndicatorPlacement, pointer: CGPoint, in area: CGRect) -> CGPoint {
		switch placement {
		case .bottomOfScreen:
			return CGPoint(x: (area.midX - size.width / 2).rounded(), y: area.minY + bottomMargin)
		case .besidePointer:
			let x = min(pointer.x + pointerOffset, area.maxX - size.width)
			let y = min(pointer.y - pointerOffset, area.maxY) - size.height
			return CGPoint(x: max(x, area.minX).rounded(), y: max(y, area.minY).rounded())
		}
	}
}

/// Never takes focus or clicks.
private final class HUDPanel: NSPanel {
	let surface = PanelSurface()

	init() {
		super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
		level = .screenSaver
		collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
		ignoresMouseEvents = true
		isOpaque = false
		backgroundColor = .clear
		hasShadow = true
		hidesOnDeactivate = false
		isReleasedWhenClosed = false
		alphaValue = 0

		contentView = surface
	}

	override var canBecomeKey: Bool { false }
	override var canBecomeMain: Bool { false }
}
