import AppKit
import SwiftUI

/// Opens the Accessibility list and keeps a card beside it, with the MacTweaks icon to drag in.
@MainActor
final class AccessHelper {
	private static let settingsBundleID = "com.apple.systempreferences"
	private static let followInterval = 0.2
	private static let windowTimeout = 15.0

	private let model: AppModel
	private let panel = AccessPanel()
	private lazy var hosting = AccessHostingView(rootView: card(isAboveWindow: false))
	private var timer: Timer?
	private var deadline = Date.distantPast
	private var hasSeenWindow = false
	private var isDragging = false

	init(model: AppModel) {
		self.model = model
		panel.surface.content.addSubview(hosting)
	}

	func open() {
		guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }

		if !AXIsProcessTrusted() { Self.removeOldEntry() }
		NSWorkspace.shared.open(url)
		deadline = .now + Self.windowTimeout
		hasSeenWindow = false
		guard timer == nil else { return }

		let timer = Timer(timeInterval: Self.followInterval, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.follow() } }
		RunLoop.main.add(timer, forMode: .common)
		self.timer = timer
	}

	/// An entry from an earlier build looks switched on in the list, but macOS refuses this build and adding it again doesn't help.
	private static func removeOldEntry() {
		guard let bundleID = Bundle.main.bundleIdentifier else { return }

		let tool = URL(fileURLWithPath: "/usr/bin/tccutil")
		try? Process.run(tool, arguments: ["reset", "Accessibility", bundleID]).waitUntilExit()
	}

	private func close() {
		timer?.invalidate()
		timer = nil
		panel.orderOut(nil)
	}

	private func follow() {
		// Closing or moving the card would pull the source away from under the drag.
		guard !isDragging else { return }
		if model.accessibilityGranted { return close() }

		let settings = NSRunningApplication.runningApplications(withBundleIdentifier: Self.settingsBundleID).first
		let window = settings.flatMap { Self.windowBounds(of: $0.processIdentifier) }
		if window != nil { hasSeenWindow = true }
		if hasSeenWindow ? settings == nil : .now > deadline { return close() }

		let frontApp = NSWorkspace.shared.frontmostApplication
		guard let window, frontApp == settings || frontApp == .current else { return panel.orderOut(nil) }

		show(beside: window)
	}

	private func show(beside window: CGRect) {
		panel.surface.apply(model.config.style)
		let screens = NSScreen.screens.map { (frame: $0.frame, visible: $0.visibleFrame) }
		let size = hosting.fittingSize
		guard let place = AccessPlacement.place(size, beside: window, screens: screens) else { return panel.orderOut(nil) }

		if hosting.rootView.isAboveWindow != place.isAboveWindow { hosting.rootView = card(isAboveWindow: place.isAboveWindow) }
		let frame = CGRect(origin: place.origin, size: size)
		if panel.frame != frame {
			panel.setFrame(frame, display: true)
			hosting.frame = CGRect(origin: .zero, size: size)
			panel.invalidateShadow()
		}
		if !panel.isVisible { panel.orderFrontRegardless() }
	}

	private func card(isAboveWindow: Bool) -> AccessCard {
		AccessCard(isAboveWindow: isAboveWindow, onDrag: { [weak self] in self?.isDragging = $0 }, close: { [weak self] in self?.close() })
	}

	/// Bounds and pid need no permission. A sheet is a window of its own, so take the largest one.
	private static func windowBounds(of pid: pid_t) -> CGRect? {
		let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
		return windows
			.filter { $0[kCGWindowOwnerPID] as? pid_t == pid && $0[kCGWindowLayer] as? Int == 0 }
			.compactMap { ($0[kCGWindowBounds] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
			.max { $0.width * $0.height < $1.width * $1.height }
	}
}

enum AccessPlacement {
	private static let gap = 12.0

	/// `window` counts from the top left of the first screen, as the window list does. The screens and the result use AppKit's bottom-left origin.
	static func place(_ size: CGSize, beside window: CGRect, screens: [(frame: CGRect, visible: CGRect)]) -> (origin: CGPoint, isAboveWindow: Bool)? {
		guard let primary = screens.first else { return nil }

		let window = CGRect(x: window.minX, y: primary.frame.maxY - window.maxY, width: window.width, height: window.height)
		func overlap(_ frame: CGRect) -> Double {
			let shared = frame.intersection(window)
			return shared.width * shared.height
		}
		let area = (screens.max { overlap($0.frame) < overlap($1.frame) } ?? primary).visible
		let x = max(area.minX, min(window.midX - size.width / 2, area.maxX - size.width)).rounded()
		let below = window.minY - gap - size.height
		let above = window.maxY + gap
		if below < area.minY, above + size.height <= area.maxY { return (CGPoint(x: x, y: above), true) }

		// With no room on either side this slides up over the window's bottom edge.
		return (CGPoint(x: x, y: max(area.minY, min(below, area.maxY - size.height))), false)
	}
}

struct AccessCard: View {
	private static let width = 420.0

	let isAboveWindow: Bool
	var onDrag: (Bool) -> Void = { _ in }
	var close: () -> Void = {}

	var body: some View {
		VStack(alignment: .leading, spacing: 12) {
			HStack(spacing: 14) {
				AppIconDragSource(onDrag: onDrag)
					.frame(width: AppIconDragView.tileSide, height: AppIconDragView.tileSide)
					.background(.quaternary, in: .rect(cornerRadius: 14))
					.overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.tertiary) }

				Image(systemName: isAboveWindow ? "arrow.down" : "arrow.up").font(.title.bold()).foregroundStyle(Color.accentColor).accessibilityHidden(true)

				VStack(alignment: .leading, spacing: 2) {
					Text("Drag MacTweaks into the list").font(.headline)
					Text("Then turn it on if it's off.").foregroundStyle(.secondary)
				}

				Spacer(minLength: 0)

				Button(action: close) { Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary) }
					.buttonStyle(.plain)
					.accessibilityLabel("Close")
					.frame(maxHeight: .infinity, alignment: .top)
			}
			.fixedSize(horizontal: false, vertical: true)

			Text("Already listed but not working? Remove it with −, then drag it in again.").font(.caption).foregroundStyle(.secondary)
		}
		.padding(14)
		.frame(width: Self.width)
	}
}

private struct AppIconDragSource: NSViewRepresentable {
	let onDrag: (Bool) -> Void

	func makeNSView(context: Context) -> AppIconDragView { AppIconDragView() }

	func updateNSView(_ view: AppIconDragView, context: Context) { view.onDrag = onDrag }
}

/// The whole tile drags, not just the icon on it.
final class AppIconDragView: NSView, NSDraggingSource {
	static let tileSide = 72.0
	private static let iconSide = 56.0

	/// What System Settings receives: the app itself, as a file.
	static var payload: NSURL { Bundle.main.bundleURL as NSURL }

	var onDrag: (Bool) -> Void = { _ in }

	private var iconFrame: CGRect {
		CGRect(x: bounds.midX - Self.iconSide / 2, y: bounds.midY - Self.iconSide / 2, width: Self.iconSide, height: Self.iconSide)
	}

	init() {
		super.init(frame: .zero)
		setAccessibilityElement(true)
		setAccessibilityRole(.image)
		setAccessibilityLabel("MacTweaks icon")
		setAccessibilityHelp("Drag it into the Accessibility list. Without dragging, use the add button at the list and choose MacTweaks.")
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("Not used") }

	override func draw(_ dirtyRect: NSRect) { NSApp.applicationIconImage.draw(in: iconFrame) }

	override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

	override func mouseDown(with event: NSEvent) {}

	override func mouseDragged(with event: NSEvent) {
		let item = NSDraggingItem(pasteboardWriter: Self.payload)
		item.setDraggingFrame(iconFrame, contents: NSApp.applicationIconImage)
		beginDraggingSession(with: [item], event: event, source: self)
	}

	func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { context == .outsideApplication ? .copy : [] }

	func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) { onDrag(true) }

	func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) { onDrag(false) }
}

/// The card is never key, so without this its close button would ignore the click.
private final class AccessHostingView: NSHostingView<AccessCard> {
	override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class AccessPanel: NSPanel {
	let surface = PanelSurface()

	init() {
		super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
		title = "Allow Accessibility"
		level = .floating
		collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
		isOpaque = false
		backgroundColor = .clear
		hasShadow = true
		hidesOnDeactivate = false
		isReleasedWhenClosed = false

		contentView = surface
	}

	override var canBecomeKey: Bool { false }
	override var canBecomeMain: Bool { false }
}
