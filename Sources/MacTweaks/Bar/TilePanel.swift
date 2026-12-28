import AppKit
import MacTweaksCore
import Observation
import SwiftUI

/// Lies on top of the blank tiles while the Dock stands still. Widgets move and grow with their tiles as one piece, so nothing is laid out or drawn again for that.
@MainActor
final class TilePanel {
	static let appearance = PanelMotion.Style(scale: 0.94, fade: 0.16)
	private static let disappearance = 0.06
	/// After this long without a change, widgets go to whole pixels.
	private static let settleTime = 0.1
	/// The panel's edge moves in steps of this while icons magnify, because a window and what is in it don't always move in the same frame.
	private static let edgeStep = 8.0

	/// The mouse went down on a widget. Then comes one of the next three, or nothing if the pointer leaves first.
	var onPress: (WidgetKind) -> Void = { _ in }
	var onClick: (WidgetKind) -> Void = { _ in }
	var onControl: (WidgetKind, TileControl) -> Void = { _, _ in }
	var onHold: (WidgetKind) -> Void = { _ in }
	var menu: (WidgetKind) -> NSMenu? = { _ in nil }

	/// In Accessibility's coordinates.
	private struct Places: Equatable {
		var panel: CGRect
		var slots: [CGRect]
		var widgets: [DockGeometry.WidgetPlace?]
		var line: CGRect
	}

	let panel = DockPanel(levelAboveDock: 1)

	private let stage = NSView()
	private let content = FlippedView()
	private let line = SeparatorLine()
	private let motion: PanelMotion
	private var tiles: [TileView] = []
	private var dock: (phase: DockReveal.Phase, geometry: DockGeometry?) = (.hidden, nil)
	private var places: Places?
	private var settling: Timer?
	/// The Dock is on its way out. What was faded out isn't prepared again until it is gone or back.
	private var isLeaving = false
	private var isFading = false

	init() {
		motion = PanelMotion(view: stage)
		panel.hasShadow = false
		panel.ignoresMouseEvents = true
		panel.allowsToolTipsWhenApplicationIsInactive = true
		content.autoresizingMask = [.width, .height]
		stage.addSubview(content)
	}

	/// Clicks only count once people can see what they click.
	fileprivate var takesClicks: Bool { motion.isMostlyVisible }

	func show(_ widgets: [BarWidget]) {
		content.subviews.forEach { $0.removeFromSuperview() }
		tiles.forEach { $0.cancelPress() }
		tiles = widgets.map { TileView(widget: $0, owner: self) }
		(tiles + [line]).forEach(content.addSubview)
		places = nil
		dockChanged(dock.phase, dock.geometry)
	}

	func dockChanged(_ phase: DockReveal.Phase, _ geometry: DockGeometry?) {
		dock = (phase, geometry)
		guard let geometry, !tiles.isEmpty else {
			isLeaving = false
			return disappear()
		}

		switch phase {
		case .shown:
			isLeaving = false
			guard follow(geometry) else { return disappear() }

			prepare()
			if !motion.isShown { appear() }
		case .waiting where motion.isShown:
			isLeaving = true
			disappear()
		case .waiting:
			// Laid out and drawn while nobody sees it, so it only has to fade in.
			if !isLeaving, place(geometry, isStill: true) { prepare() }
		case .hidden: disappear()
		}
	}

	private func prepare() {
		guard !panel.isVisible else { return }

		panel.contentView = stage
		content.layoutSubtreeIfNeeded()
		panel.orderFrontRegardless()
	}

	private func appear() {
		// Setting it at all makes macOS send clicks on see-through areas here too, not to the Dock.
		panel.ignoresMouseEvents = false
		isFading = false
		motion.show(Self.appearance, from: CGPoint(x: stage.bounds.midX, y: 0))
		tiles.forEach { $0.findPointer() }
	}

	private func disappear() {
		settling?.invalidate()
		panel.ignoresMouseEvents = true
		tiles.forEach { $0.reset() }
		if motion.isShown {
			isFading = true
			motion.hide(in: Self.disappearance) { [weak self] in self?.putAway() }
		} else if !isFading, panel.isVisible {
			putAway()
		}
	}

	private func putAway() {
		isFading = false
		panel.orderOut(nil)
		// SwiftUI goes on drawing clocks in a hidden window, which costs over 1 % of a core for one that ticks each second.
		panel.contentView = nil
	}

	/// False when nothing would be on the Dock's display.
	private func follow(_ geometry: DockGeometry) -> Bool {
		settling?.invalidate()
		guard motion.isShown, places != nil else { return place(geometry, isStill: true) }

		let timer = Timer(timeInterval: Self.settleTime, repeats: false) { [weak self] _ in MainActor.assumeIsolated { _ = self?.place(geometry, isStill: true) } }
		RunLoop.main.add(timer, forMode: .common)
		settling = timer
		return place(geometry, isStill: false)
	}

	/// False when nothing would be on the Dock's display.
	private func place(_ geometry: DockGeometry, isStill: Bool) -> Bool {
		let scale = scale(of: geometry.display), glass = geometry.glass(scale: scale)
		let kinds = tiles.map(\.widget.kind), frames = geometry.frames(for: kinds)
		let slots = frames.map { frame in
			guard !frame.isNull else { return CGRect.null }

			let left = frame.minX.aligned(to: scale)
			return CGRect(x: left, y: glass.minY, width: frame.maxX.aligned(to: scale) - left, height: glass.height)
		}
		let widgets = zip(kinds, frames).map { geometry.place(in: $1, tiles: $0.tiles, scale: scale, isStill: isStill) }
		let line = geometry.separatorLine(scale: scale)
		var area = slots.reduce(line) { $0.union($1) }
		let left = (area.minX / Self.edgeStep).rounded(.down) * Self.edgeStep
		area = CGRect(x: left, y: glass.minY, width: area.maxX.rounded(.up) - left, height: glass.height)
		// Cut off at the Dock's own display, or tiles at its edge would show on a display below it.
		area = area.intersection(geometry.display)
		guard area.width >= 1, area.height >= 1 else { return false }

		let new = Places(panel: area, slots: slots, widgets: widgets, line: line)
		guard new != places else { return true }

		let old = places
		places = new
		CATransaction.begin()
		CATransaction.setDisableActions(true)
		defer { CATransaction.commit() }
		if area != old?.panel {
			// Accessibility counts from the top left of the first display, AppKit from its bottom left.
			let top = CGDisplayBounds(CGMainDisplayID()).height - area.minY
			panel.setFrame(CGRect(x: area.minX, y: top - area.height, width: area.width, height: area.height), display: false)
			stage.frame = CGRect(origin: .zero, size: area.size)
		}
		for (index, tile) in tiles.enumerated() {
			tile.isHidden = widgets[index] == nil
			guard var widget = widgets[index] else { continue }

			widget.center.x -= area.minX
			widget.center.y -= area.minY
			tile.place(widget, in: slots[index].offsetBy(dx: -area.minX, dy: -area.minY))
		}
		self.line.frame = line.offsetBy(dx: -area.minX, dy: -area.minY)
		return true
	}

	/// Pixels per point.
	private func scale(of display: CGRect) -> CGFloat {
		let bottom = CGDisplayBounds(CGMainDisplayID()).height - display.maxY
		return NSScreen.screens.first { $0.frame.origin == CGPoint(x: display.minX, y: bottom) }?.backingScaleFactor ?? panel.backingScaleFactor
	}

	private func tile(_ kind: WidgetKind) -> TileView? { motion.isShown ? tiles.first { $0.widget.kind == kind && !$0.isHidden } : nil }

	/// What a card stands on, in AppKit's coordinates: as wide as the widget is drawn, and as high as the Dock's bar, so the card doesn't touch it. Nil while the widget can't be seen.
	func frame(of kind: WidgetKind) -> CGRect? {
		tile(kind).map { tile in panel.convertToScreen(tile.convert(CGRect(x: tile.drawn.minX, y: 0, width: tile.drawn.width, height: tile.bounds.height), to: nil)) }
	}

	/// The widget's part of the Dock, also what is below it, because the pointer rests at the very edge of the display.
	func area(of kind: WidgetKind) -> CGRect? {
		guard let tile = tile(kind), let display = dock.geometry?.display else { return nil }

		let frame = panel.convertToScreen(tile.convert(tile.bounds, to: nil))
		let bottom = min(frame.minY, CGDisplayBounds(CGMainDisplayID()).height - display.maxY)
		return CGRect(x: frame.minX, y: bottom, width: frame.width, height: frame.maxY - bottom)
	}
}

/// Shows on all Spaces and over full-screen apps, just above the Dock. Never activates MacTweaks.
class DockPanel: NSPanel {
	init(levelAboveDock: Int) {
		super.init(contentRect: CGRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
		level = NSWindow.Level(Int(CGWindowLevelForKey(.dockWindow)) + levelAboveDock)
		collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
		isOpaque = false
		backgroundColor = .clear
		hidesOnDeactivate = false
		isReleasedWhenClosed = false
		animationBehavior = .none
	}

	override var canBecomeKey: Bool { false }
	override var canBecomeMain: Bool { false }
	/// AppKit would push a panel that slides out of the display back in.
	override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class FlippedView: NSView {
	override var isFlipped: Bool { true }
}

private final class SeparatorLine: NSView {
	/// As the Dock draws its own divider.
	private static let opacity = 0.31

	override func hitTest(_ point: NSPoint) -> NSView? { nil }

	override func draw(_ dirtyRect: NSRect) {
		NSColor.labelColor.withAlphaComponent(Self.opacity).setFill()
		bounds.fill()
	}
}

/// One widget. Clicks are handled here, because SwiftUI's own controls don't tell a click from a hold.
private final class TileView: NSView {
	private static let holdDelay = 0.35
	/// Clicks fall through fully clear pixels to the Dock, so the whole tile gets a colour nobody can see.
	private static let clickableOpacity = 0.02

	/// What the mouse went down on. It only counts when the mouse goes up on the same.
	private enum Target: Equatable { case widget, control(String) }

	let widget: BarWidget

	private let look = TileLook()
	private let hosting: NSView
	/// In this view's coordinates.
	private var widgetPlace: DockGeometry.WidgetPlace?
	private weak var owner: TilePanel?
	private var hold: Timer?
	private var target: Target?
	private var controlElements: [String: ControlElement] = [:]

	init(widget: BarWidget, owner: TilePanel) {
		self.widget = widget
		self.owner = owner
		let hosting = NSHostingView(rootView: SharpTile(look: look, content: widget.tile))
		hosting.sizingOptions = []
		self.hosting = hosting
		super.init(frame: .zero)

		wantsLayer = true
		layer?.backgroundColor = CGColor(gray: 0, alpha: Self.clickableOpacity)
		appearance = NSAppearance(named: .darkAqua)
		autoresizesSubviews = false
		addSubview(hosting)
		addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
	}

	required init?(coder: NSCoder) { fatalError("Not used") }

	override var isFlipped: Bool { true }
	override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
	override func hitTest(_ point: NSPoint) -> NSView? { !isHidden && frame.contains(point) ? self : nil }

	/// The slot takes the clicks, the widget is what people see in it. Both in the panel's coordinates.
	func place(_ widget: DockGeometry.WidgetPlace, in slot: CGRect) {
		var widget = widget
		widget.center.x -= slot.minX
		widget.center.y -= slot.minY
		(frame, widgetPlace) = (slot, widget)
		let size = CGSize(width: widget.size.width * SharpTile.density, height: widget.size.height * SharpTile.density)
		let place = CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
		if hosting.frame.size != size { hosting.frame = place } else { hosting.setFrameOrigin(place.origin) }
		grow()
		// Buttons move under a still pointer while icons magnify.
		if look.isHovered { findPointer() }
	}

	/// What people see, in this view.
	fileprivate var drawn: CGRect { widgetPlace?.frame ?? .zero }

	override func layout() {
		super.layout()
		grow()
	}

	/// Only the layer grows. The place of a view's own layer belongs to AppKit, `sublayerTransform` doesn't.
	private func grow() {
		guard let layer, let widgetPlace else { return }

		// Both have the same middle, so it doesn't matter which way up AppKit laid out the layers.
		let scale = widgetPlace.growth / SharpTile.density, (x, y) = (bounds.midX - layer.anchorPoint.x * bounds.width, bounds.midY - layer.anchorPoint.y * bounds.height)
		let transform = CATransform3DMakeTranslation(x * (1 - scale) + widgetPlace.center.x - bounds.midX, y * (1 - scale), 0)
		CATransaction.begin()
		CATransaction.setDisableActions(true)
		layer.sublayerTransform = CATransform3DScale(transform, scale, scale, 1)
		CATransaction.commit()
	}

	/// The panel can also appear under the pointer.
	func findPointer() {
		guard let window else { return }

		let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
		if bounds.contains(point) { hover(at: point) } else { unhover() }
	}

	func cancelPress() {
		hold?.invalidate()
		(hold, target) = (nil, nil)
		if look.isPressed { look.isPressed = false }
		if look.pressedControl != nil { look.pressedControl = nil }
	}

	func reset() {
		cancelPress()
		unhover()
	}

	// MARK: Buttons

	private var controls: [TileControl] { widget.controls(in: widgetPlace?.size ?? .zero) }

	fileprivate func control(_ id: String) -> TileControl? { controls.first { $0.id == id } }

	/// A control's place in this view.
	fileprivate func frame(of control: TileControl) -> CGRect {
		let (frame, growth, drawn) = (control.frame, widgetPlace?.growth ?? 1, drawn)
		return CGRect(x: drawn.minX + frame.minX * growth, y: drawn.minY + frame.minY * growth, width: frame.width * growth, height: frame.height * growth)
	}

	private func control(at point: CGPoint) -> TileControl? { controls.first { frame(of: $0).contains(point) } }

	private func target(at point: CGPoint) -> Target? {
		guard bounds.contains(point) else { return nil }
		return control(at: point).map { .control($0.id) } ?? .widget
	}

	private func hover(at point: CGPoint) {
		let control = control(at: point)
		if !look.isHovered { look.isHovered = true }
		let id = control.flatMap { $0.isEnabled ? $0.id : nil }
		if look.hoveredControl != id { look.hoveredControl = id }
		if toolTip != control?.title { toolTip = control?.title }
	}

	private func unhover() {
		if look.isHovered { look.isHovered = false }
		if look.hoveredControl != nil { look.hoveredControl = nil }
		if toolTip != nil { toolTip = nil }
	}

	// MARK: Mouse

	private func point(of event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

	override func mouseEntered(with event: NSEvent) { hover(at: point(of: event)) }
	override func mouseMoved(with event: NSEvent) { hover(at: point(of: event)) }
	override func mouseExited(with event: NSEvent) { unhover() }

	override func mouseDown(with event: NSEvent) {
		if event.modifierFlags.contains(.control) { return rightMouseDown(with: event) }

		cancelPress()
		guard owner?.takesClicks == true else { return }

		let control = control(at: point(of: event))
		target = control.map { .control($0.id) } ?? .widget
		if let control { look.pressedControl = control.isEnabled ? control.id : nil } else { look.isPressed = true }
		owner?.onPress(widget.kind)
		let timer = Timer(timeInterval: Self.holdDelay, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.held() } }
		RunLoop.main.add(timer, forMode: .common)
		hold = timer
	}

	override func mouseDragged(with event: NSEvent) { if target != target(at: point(of: event)) { cancelPress() } }

	override func mouseUp(with event: NSEvent) {
		let pressed = target
		cancelPress()
		guard let pressed, pressed == target(at: point(of: event)) else { return }

		switch pressed {
		case .widget: owner?.onClick(widget.kind)
		case .control(let id): use(id)
		}
		// A click can put other buttons under a still pointer.
		hover(at: point(of: event))
	}

	override func rightMouseDown(with event: NSEvent) {
		cancelPress()
		if owner?.takesClicks == true, let menu = owner?.menu(widget.kind) { NSMenu.popUpContextMenu(menu, with: event, for: self) }
	}

	private func held() {
		cancelPress()
		// The release can get lost, for example when the pad's key went down in between.
		if NSEvent.pressedMouseButtons & 1 == 1 { owner?.onHold(widget.kind) }
	}

	@discardableResult
	fileprivate func use(_ id: String) -> Bool {
		guard let control = control(id), control.isEnabled else { return false }

		owner?.onControl(widget.kind, control)
		return true
	}

	// MARK: Accessibility

	override func isAccessibilityElement() -> Bool { true }
	/// VoiceOver doesn't look for buttons inside of a button.
	override func accessibilityRole() -> NSAccessibility.Role? { controls.isEmpty ? .button : .group }
	override func accessibilityLabel() -> String? { widget.kind.title }
	override func accessibilityValue() -> Any? { widget.value }
	override func accessibilityFrame() -> NSRect { NSAccessibility.screenRect(fromView: self, rect: drawn) }

	/// The same objects each time, or VoiceOver would lose its place.
	override func accessibilityChildren() -> [Any]? {
		let ids = controls.map(\.id)
		controlElements = controlElements.filter { ids.contains($0.key) }
		return ids.map { id in
			let element = controlElements[id] ?? ControlElement(id: id, tile: self)
			controlElements[id] = element
			return element
		}
	}

	override func accessibilityPerformPress() -> Bool {
		owner?.onPress(widget.kind)
		owner?.onClick(widget.kind)
		return true
	}

	override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
		[NSAccessibilityCustomAction(name: "Open") { [weak self] in
			guard let self else { return false }

			owner?.onHold(widget.kind)
			return true
		}]
	}
}

/// A button on a tile, for VoiceOver.
private final class ControlElement: NSAccessibilityElement {
	private let id: String
	private weak var tile: TileView?

	init(id: String, tile: TileView) {
		self.id = id
		self.tile = tile
		super.init()
	}

	/// VoiceOver only asks on the main thread.
	private func read<Value: Sendable>(_ value: @MainActor (TileView, TileControl) -> Value) -> Value? {
		MainActor.assumeIsolated { tile.flatMap { tile in tile.control(id).map { value(tile, $0) } } }
	}

	override func accessibilityRole() -> NSAccessibility.Role? { .button }
	override func accessibilityParent() -> Any? { tile }
	override func accessibilityLabel() -> String? { read { $1.title } }
	override func isAccessibilityEnabled() -> Bool { read { $1.isEnabled } ?? false }
	override func accessibilityFrame() -> NSRect { read { NSAccessibility.screenRect(fromView: $0, rect: $0.frame(of: $1)) } ?? .zero }
	override func accessibilityPerformPress() -> Bool { read { $0.use($1.id) } ?? false }
}

@MainActor
@Observable
final class TileLook {
	var isHovered = false
	var isPressed = false
	var hoveredControl: String?
	var pressedControl: String?
}

/// A tile as one picture with at least two pixels per point, also on displays that have one. So it stays sharp while its layer grows.
struct SharpTile: View {
	static let density = 2.0

	let look: TileLook
	let content: AnyView

	var body: some View {
		GeometryReader { proxy in
			let size = proxy.size
			TileFrame(look: look, content: content)
				.environment(\.displayScale, Self.density)
				.frame(width: size.width / Self.density, height: size.height / Self.density)
				.scaleEffect(Self.density, anchor: .topLeading)
				.frame(width: size.width, height: size.height, alignment: .topLeading)
				// Without it, SwiftUI draws text for the display first and makes that larger.
				.drawingGroup()
		}
	}
}

/// The dark tile a widget draws on. Lights up under the pointer, but nothing on it moves for that.
struct TileFrame: View {
	private static let cornerShare = 0.28

	let look: TileLook
	let content: AnyView

	var body: some View {
		GeometryReader { proxy in
			let size = proxy.size
			content
				.environment(\.tileSize, size)
				.environment(\.hoveredControl, look.hoveredControl)
				.environment(\.pressedControl, look.pressedControl)
				.foregroundStyle(.white)
				.frame(width: size.width, height: size.height)
				.background { HoverLight(opacity: look.isPressed ? 0.12 : look.isHovered ? 0.06 : 0, shape: Rectangle()) }
				.darkSurface(cornerRadius: size.height * Self.cornerShare)
		}
	}
}
