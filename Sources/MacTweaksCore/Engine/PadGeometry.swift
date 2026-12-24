import CoreGraphics
import Foundation

/// Normalised pad areas, origin bottom-left. Shared by the engine and the settings diagram.
public enum PadGeometry {
	public static let topRowY = 0.78
	public static let sideWidth = 0.13
	public static let bottomHeight = 0.16
	public static let maxWeightedButtons = 3

	public static func zone(at point: CGPoint, in layout: Layout) -> PadZone {
		let (x, y) = (point.x, point.y)
		if y > topRowY { return layout.buttonsEnabled && !layout.buttons.isEmpty ? .button(buttonIndex(at: x, in: layout)) : .passthrough }
		if x < sideWidth { return layout.left == nil ? .passthrough : .slider(.left) }
		if x > 1 - sideWidth { return layout.right == nil ? .passthrough : .slider(.right) }
		if y < bottomHeight { return layout.bottom == nil ? .passthrough : .slider(.bottom) }

		return layout.drawEnabled ? .draw : .passthrough
	}

	/// The part's area even while it is switched off, so the diagram can show it. Zero for passthrough or a missing button.
	public static func rect(for zone: PadZone, in layout: Layout) -> CGRect {
		let innerWidth = 1 - 2 * sideWidth
		switch zone {
		case .button(let index):
			guard layout.buttons.indices.contains(index) else { return .zero }

			let edges = buttonEdges(in: layout)
			return CGRect(x: edges[index], y: topRowY, width: edges[index + 1] - edges[index], height: 1 - topRowY)
		case .slider(.left): return CGRect(x: 0, y: 0, width: sideWidth, height: topRowY)
		case .slider(.right): return CGRect(x: 1 - sideWidth, y: 0, width: sideWidth, height: topRowY)
		case .slider(.bottom): return CGRect(x: sideWidth, y: 0, width: innerWidth, height: bottomHeight)
		case .draw: return CGRect(x: sideWidth, y: bottomHeight, width: innerWidth, height: topRowY - bottomHeight)
		case .passthrough: return .zero
		}
	}

	static func buttonIndex(at x: Double, in layout: Layout) -> Int {
		let rightEdges = buttonEdges(in: layout).dropFirst()
		return min(rightEdges.prefix { $0 <= x }.count, layout.buttons.count - 1)
	}

	/// Count + 1 edges from 0 to 1.
	private static func buttonEdges(in layout: Layout) -> [Double] {
		let buttons = layout.buttons
		let weights = buttons.map { buttons.count <= maxWeightedButtons ? $0.clampedWeight : 1 }
		let total = weights.reduce(0, +)
		return weights.reduce(into: [0]) { edges, weight in edges.append(edges[edges.count - 1] + weight / total) }
	}
}
