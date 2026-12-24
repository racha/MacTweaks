import AppKit
import MacTweaksCore
import SwiftUI

/// The one card that can be open. It closes when the pointer leaves it and its widget. When the Dock hides because the pointer moved up into the card, it stays.
@MainActor
final class CardPanel {
	static let appearance = PanelMotion.Style(scale: 0.92, fade: 0.12, spring: (stiffness: 1100, damping: 58))
	private nonisolated static let disappearance = 0.1
	private static let disappearanceWithDock = 0.06
	private static let pointerInterval = 1.0 / 60
	/// Space for the shadow. Below the card there is only the gap to its widget.
	private static let margin = NSEdgeInsets(top: 24, left: 30, bottom: 20, right: 30)
	private static let escapeKey: UInt16 = 53
	private static let cornerRadius = 20.0

	/// Nil while no card is open.
	private(set) var kind: WidgetKind?
	var onClose: () -> Void = {}
	/// Where a widget is. Nil while it can't be seen, and then its last place still counts, because the Dock hides as soon as the pointer moves up to the card.
	var widgetArea: (WidgetKind) -> CGRect? = { _ in nil }

	private let panel = KeyablePanel(levelAboveDock: 2)
	/// Clicks there open and close cards on their own.
	private let tilePanel: NSPanel
	private var hosting: NSView?
	private let stage = NSView()
	private let motion: PanelMotion
	private var place: (widget: CGRect, area: CGRect)?
	/// Without the margin.
	private var cardFrame = CGRect.zero
	private var lastWidgetArea = CGRect.zero
	private var rule = CardRule()
	private var pointerCheck: Timer?
	private var monitors: [Any] = []
	private var appObserver: NSObjectProtocol?

	init(tilePanel: NSPanel) {
		self.tilePanel = tilePanel
		motion = PanelMotion(view: stage)
		// The system's shadow doesn't follow a layer that grows, so the card brings its own.
		panel.hasShadow = false
		let shadow = NSShadow()
		shadow.shadowColor = .black.withAlphaComponent(0.45)
		shadow.shadowBlurRadius = 9
		shadow.shadowOffset = CGSize(width: 0, height: -3)
		stage.shadow = shadow
		panel.contentView?.addSubview(stage)
		panel.appearance = NSAppearance(named: .darkAqua)
		panel.onClose = { [weak self] in self?.close() }
	}

	func open(_ widget: BarWidget, above frame: CGRect) {
		close()
		guard let screen = NSScreen.screens.first(where: { $0.frame.intersects(frame) }) ?? .main else { return }

		kind = widget.kind
		rule = CardRule()
		place = (frame, screen.visibleFrame)
		lastWidgetArea = frame
		// A new view each time, so the card starts fresh and its text field takes the focus.
		let card = widget.card.fixedSize().darkSurface(cornerRadius: Self.cornerRadius).onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] in self?.resize(to: $0) }
		let hosting = NSHostingView(rootView: card)
		self.hosting?.removeFromSuperview()
		self.hosting = hosting
		stage.addSubview(hosting)
		resize(to: hosting.fittingSize)
		hosting.layoutSubtreeIfNeeded()

		panel.takesKeyboard = widget.cardTakesKeyboard
		panel.setAccessibilityLabel(widget.kind.title)
		if panel.takesKeyboard {
			SettingsWindowController.installMainMenu()
			panel.makeKeyAndOrderFront(nil)
		}
		panel.orderFrontRegardless()
		panel.ignoresMouseEvents = false
		motion.show(Self.appearance, from: CGPoint(x: min(max(frame.midX - cardFrame.minX, 0), cardFrame.width), y: 0), isNew: true)
		watch()
	}

	/// Closes without delay, unless the pointer is on the card or on its way there.
	func dockIsHiding() { checkPointer(isDockHiding: true) }

	func close(in duration: Double = disappearance) {
		guard kind != nil else { return }

		kind = nil
		pointerCheck?.invalidate()
		pointerCheck = nil
		panel.ignoresMouseEvents = true
		monitors.forEach(NSEvent.removeMonitor)
		monitors = []
		appObserver.map(NSWorkspace.shared.notificationCenter.removeObserver)
		appObserver = nil
		motion.hide(in: duration) { [weak self] in
			guard let self else { return }

			panel.orderOut(nil)
			hosting?.removeFromSuperview()
			hosting = nil
		}
		onClose()
	}

	/// Cards can grow while they are open. The bottom edge stays above the Dock.
	private func resize(to size: CGSize) {
		guard kind != nil, let place, let hosting, size.width > 0, size.height > 0 else { return }

		let frame = CGRect(origin: CardPlacement.origin(for: size, above: place.widget, in: place.area), size: size)
		guard frame != cardFrame || hosting.frame.size != size else { return }

		cardFrame = frame
		let margin = Self.margin
		panel.setFrame(CGRect(x: frame.minX - margin.left, y: frame.minY - margin.bottom, width: size.width + margin.left + margin.right, height: size.height + margin.top + margin.bottom), display: true)
		stage.frame = CGRect(origin: CGPoint(x: margin.left, y: margin.bottom), size: size)
		hosting.frame = stage.bounds
		stage.layer?.shadowPath = CGPath(roundedRect: stage.bounds, cornerWidth: Self.cornerRadius, cornerHeight: Self.cornerRadius, transform: nil)
	}

	private func checkPointer(isDockHiding: Bool = false) {
		guard let kind else { return }

		if let area = widgetArea(kind) { lastWidgetArea = area }
		let isInside = CardRule.contains(NSEvent.mouseLocation, card: cardFrame, widget: lastWidgetArea)
		// Menus and text selection run the main loop in a mode of their own.
		let isBusy = NSEvent.pressedMouseButtons != 0 || RunLoop.main.currentMode == .eventTracking
		guard rule.shouldClose(isInside: isInside, isBusy: isBusy, isDockHiding: isDockHiding, time: ProcessInfo.processInfo.systemUptime) else { return }

		close(in: isDockHiding ? Self.disappearanceWithDock : Self.disappearance)
	}

	private func watch() {
		checkPointer()
		// Asked instead of told: no event says that the pointer left an area made of two windows and a gap.
		let timer = Timer(timeInterval: Self.pointerInterval, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.checkPointer() } }
		RunLoop.main.add(timer, forMode: .common)
		pointerCheck = timer
		let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
		monitors = [
			// Other apps' events. Clicks the pad keeps for itself never get here, so the card stays open while the pad is used.
			NSEvent.addGlobalMonitorForEvents(matching: clicks.union(.keyDown)) { [weak self] event in
				MainActor.assumeIsolated { if event.type != .keyDown || event.keyCode == Self.escapeKey { self?.close() } }
			},
			NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
				MainActor.assumeIsolated { if let self, event.window !== self.panel, event.window !== self.tilePanel { self.close() } }
				return event
			},
			NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
				let isTaken = MainActor.assumeIsolated {
					guard let self, event.keyCode == Self.escapeKey else { return false }

					self.close()
					return true
				}
				return isTaken ? nil : event
			},
		].compactMap { $0 }
		appObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
			MainActor.assumeIsolated { self?.close() }
		}
	}
}

private final class KeyablePanel: DockPanel {
	var takesKeyboard = false
	var onClose: () -> Void = {}

	override var canBecomeKey: Bool { takesKeyboard }
	/// ⌘W. A panel without a title bar would only beep.
	override func performClose(_ sender: Any?) { onClose() }
}
