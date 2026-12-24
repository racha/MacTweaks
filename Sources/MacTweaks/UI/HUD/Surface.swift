import AppKit
import MacTweaksCore
import SwiftUI

extension AppStyle {
	var title: String {
		switch self {
		case .flat: "Flat"
		case .transparent: "Transparent"
		}
	}
}

private struct AppStyleKey: EnvironmentKey { static let defaultValue = AppStyle.transparent }

extension EnvironmentValues {
	var appStyle: AppStyle {
		get { self[AppStyleKey.self] }
		set { self[AppStyleKey.self] = newValue }
	}
}

enum SurfaceKind {
	/// Floats over other content.
	case panel
	/// Something to click. Filled with the accent colour while it is on.
	case control(isOn: Bool)
}

extension View {
	/// The background of a floating panel or a control in the chosen style. Content, such as form cards, doesn't use it.
	func surface(_ kind: SurfaceKind, in shape: some SwiftUI.Shape) -> some View { modifier(Surface(kind: kind, shape: shape)) }
}

private struct Surface<S: SwiftUI.Shape>: ViewModifier {
	let kind: SurfaceKind
	let shape: S

	@Environment(\.appStyle) private var style
	@Environment(\.colorSchemeContrast) private var contrast

	func body(content: Content) -> some View {
		content.background(fill, in: shape).overlay { if contrast == .increased { shape.stroke(.secondary) } }
	}

	private var fill: AnyShapeStyle {
		switch kind {
		case .panel: style == .flat ? AnyShapeStyle(Color(nsColor: .windowBackgroundColor)) : AnyShapeStyle(.regularMaterial)
		case .control(let isOn): isOn ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary.opacity(0.6))
		}
	}
}

/// The rounded background of a floating window. SwiftUI's materials don't blur what is behind a window on every macOS, so this is AppKit.
final class PanelSurface: NSView {
	private static let cornerRadius = 16.0

	/// Holds the panel's views. It has no size of its own, so none of the backgrounds resizes the window.
	let content = NSView()

	private var applied: (style: AppStyle, hasEdge: Bool)?

	func apply(_ style: AppStyle) {
		let hasEdge = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
		guard applied == nil || applied! != (style, hasEdge) else { return }

		applied = (style, hasEdge)
		content.removeFromSuperview()
		subviews.forEach { $0.removeFromSuperview() }
		fill(self, with: background(style, hasEdge: hasEdge))
		window?.invalidateShadow()
	}

	private func background(_ style: AppStyle, hasEdge: Bool) -> NSView {
		if style == .flat {
			let box = NSBox()
			box.boxType = .custom
			box.titlePosition = .noTitle
			box.contentViewMargins = .zero
			box.cornerRadius = Self.cornerRadius
			box.fillColor = .windowBackgroundColor
			box.borderColor = .secondaryLabelColor
			box.borderWidth = hasEdge ? 1 : 0
			fill(box, with: content)
			return box
		}
		let effect = NSVisualEffectView()
		effect.material = .hudWindow
		effect.state = .active
		effect.maskImage = Self.mask
		fill(effect, with: content)
		return effect
	}

	private func fill(_ parent: NSView, with child: NSView) {
		child.frame = parent.bounds
		child.autoresizingMask = [.width, .height]
		parent.addSubview(child)
	}

	// A window's blur ignores layer corners, only a mask image rounds it.
	private static let mask: NSImage = {
		let side = 2 * cornerRadius + 1
		let image = NSImage(size: CGSize(width: side, height: side), flipped: false) { rect in
			NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
			return true
		}
		image.capInsets = NSEdgeInsets(top: cornerRadius, left: cornerRadius, bottom: cornerRadius, right: cornerRadius)
		image.resizingMode = .stretch
		return image
	}()
}
