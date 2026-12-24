import AppKit

/// Fades a view in and out while it grows a little. Moves its layer only, so nothing inside is laid out or drawn again.
@MainActor
final class PanelMotion {
	struct Style {
		/// The size it starts at.
		var scale: Double
		var fade: Double
		/// Nil grows as long as it fades.
		var spring: (stiffness: Double, damping: Double)?
	}

	private static let key = "motion"
	private static let mostlyVisible = 0.5

	let view: NSView
	private(set) var isShown = false
	/// The place that stands still while the view grows, in its own coordinates with y up.
	private var anchor = CGPoint.zero
	private var count = 0

	init(view: NSView) {
		self.view = view
		view.wantsLayer = true
		view.alphaValue = 0
	}

	/// What is on screen right now, in the middle of an animation too.
	private var opacity: Double { Double(view.layer?.presentation()?.opacity ?? view.layer?.opacity ?? 0) }
	private var scale: Double { view.layer?.presentation()?.value(forKeyPath: "transform.scale.x") as? Double ?? 1 }
	var isMostlyVisible: Bool { isShown && opacity > Self.mostlyVisible }

	/// Goes on from what is on screen, so it can turn around at any time. New content starts small again.
	func show(_ style: Style, from anchor: CGPoint, isNew: Bool = false) {
		let (opacity, isHidden) = (opacity, isNew || opacity < 0.01)
		self.anchor = anchor
		start(to: 1, from: opacity, scales: Self.reducesMotion ? (1, 1) : (isHidden ? style.scale : scale, 1), style)
	}

	/// Stays where it is. `completion` doesn't come when it is shown again before the end.
	func hide(in duration: Double, then completion: @escaping @MainActor () -> Void) {
		let scale = Self.reducesMotion ? 1 : scale
		start(to: 0, from: opacity, scales: (scale, scale), Style(scale: scale, fade: duration), then: completion)
	}

	private static var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

	private func start(to end: Double, from opacity: Double, scales: (from: Double, to: Double), _ style: Style, then completion: (@MainActor () -> Void)? = nil) {
		count += 1
		let started = count
		isShown = end > 0
		CATransaction.begin()
		CATransaction.setDisableActions(true)
		CATransaction.setCompletionBlock { [weak self] in MainActor.assumeIsolated { if self?.count == started { completion?() } } }
		view.alphaValue = end

		let fade = CABasicAnimation(keyPath: "opacity")
		(fade.fromValue, fade.toValue, fade.duration) = (opacity, end, style.fade)
		fade.timingFunction = CAMediaTimingFunction(name: .easeOut)

		let growth = style.spring.map { spring in
			let animation = CASpringAnimation(keyPath: "transform")
			(animation.stiffness, animation.damping) = (spring.stiffness, spring.damping)
			animation.duration = animation.settlingDuration
			return animation
		} ?? CABasicAnimation(keyPath: "transform")
		if style.spring == nil { (growth.duration, growth.timingFunction) = (style.fade, fade.timingFunction) }
		(growth.fromValue, growth.toValue) = (transform(scales.from), transform(scales.to))

		view.layer?.add(fade, forKey: Self.key + "Fade")
		view.layer?.add(growth, forKey: Self.key + "Growth")
		CATransaction.commit()
	}

	/// Around `anchor`. A view's layer turns around its own anchor point, which belongs to AppKit.
	private func transform(_ scale: Double) -> NSValue {
		guard let layer = view.layer else { return NSValue(caTransform3D: CATransform3DIdentity) }

		let x = anchor.x - layer.anchorPoint.x * layer.bounds.width, y = anchor.y - layer.anchorPoint.y * layer.bounds.height
		return NSValue(caTransform3D: CATransform3DScale(CATransform3DMakeTranslation(x * (1 - scale), y * (1 - scale), 0), scale, scale, 1))
	}
}
