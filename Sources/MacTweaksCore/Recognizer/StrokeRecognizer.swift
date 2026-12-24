import CoreGraphics
import Foundation

public struct StrokeMatch {
	public var shapeID: UUID
	public var score: Double

	public init(shapeID: UUID, score: Double) {
		self.shapeID = shapeID
		self.score = score
	}
}

/// $1 unistroke matching with only a little rotation, so "swipe up" never reads as "swipe right".
public struct StrokeRecognizer {
	static let acceptScore = 0.80
	static let acceptLead = 0.05
	static let conflictScore = 0.85

	private static let pointCount = 64
	private static let lineRatio = 0.3
	private static let maxRotation = 15 * Double.pi / 180
	private static let rotationTolerance = Double.pi / 180
	private static let goldenRatio = (5.0.squareRoot() - 1) / 2
	private static let halfDiagonal = 0.5 * 2.0.squareRoot()

	public init() {}

	/// 0...1. Degenerate input scores 0.
	public func score(_ a: [CGPoint], _ b: [CGPoint]) -> Double {
		guard let a = normalized(a), let b = normalized(b) else { return 0 }

		return normalizedScore(a, b)
	}

	/// Nil when nothing is close enough or two shapes are too close to call.
	public func match(_ stroke: [CGPoint], in shapes: [Shape]) -> StrokeMatch? {
		let ranked = ranked([stroke], in: shapes)
		guard let best = ranked.first, best.score >= Self.acceptScore else { return nil }
		guard ranked.count < 2 || best.score - ranked[1].score >= Self.acceptLead else { return nil }

		return StrokeMatch(shapeID: best.shape.id, score: best.score)
	}

	/// The closest existing shape that new samples could be mistaken for.
	public func conflict(samples: [[CGPoint]], with shapes: [Shape]) -> Shape? {
		ranked(samples, in: shapes).first { $0.score >= Self.conflictScore }?.shape
	}

	private func ranked(_ strokes: [[CGPoint]], in shapes: [Shape]) -> [(shape: Shape, score: Double)] {
		let strokes = strokes.compactMap(normalized)
		return shapes.map { shape in
			let samples = shape.samples.compactMap(normalized)
			let scores = strokes.flatMap { stroke in samples.map { normalizedScore(stroke, $0) } }
			return (shape, scores.max() ?? 0)
		}.sorted { $0.score > $1.score }
	}

	private func normalizedScore(_ a: [CGPoint], _ b: [CGPoint]) -> Double {
		max(0, 1 - bestDistance(a, b) / Self.halfDiagonal)
	}

	/// Golden-section search for the rotation with the smallest average point distance.
	private func bestDistance(_ a: [CGPoint], _ b: [CGPoint]) -> Double {
		let ratio = Self.goldenRatio
		var (low, high) = (-Self.maxRotation, Self.maxRotation)
		var (left, right) = (high - ratio * (high - low), low + ratio * (high - low))
		var (leftDistance, rightDistance) = (distance(a, b, rotatedBy: left), distance(a, b, rotatedBy: right))
		while high - low > Self.rotationTolerance {
			if leftDistance < rightDistance {
				(high, right, rightDistance) = (right, left, leftDistance)
				left = high - ratio * (high - low)
				leftDistance = distance(a, b, rotatedBy: left)
			} else {
				(low, left, leftDistance) = (left, right, rightDistance)
				right = low + ratio * (high - low)
				rightDistance = distance(a, b, rotatedBy: right)
			}
		}
		return min(leftDistance, rightDistance)
	}

	private func distance(_ a: [CGPoint], _ b: [CGPoint], rotatedBy angle: Double) -> Double {
		let (sine, cosine) = (sin(angle), cos(angle))
		let total = zip(a, b).reduce(0) { sum, pair in
			let (p, q) = pair
			return sum + hypot(p.x * cosine - p.y * sine - q.x, p.x * sine + p.y * cosine - q.y)
		}
		return total / Double(a.count)
	}

	/// Evenly spaced points, centred on the origin, scaled to a unit box. Nil when the stroke has no usable length.
	private func normalized(_ stroke: [CGPoint]) -> [CGPoint]? {
		guard let points = resampled(stroke) else { return nil }

		let (xs, ys) = (points.map(\.x), points.map(\.y))
		let (width, height) = (xs.max()! - xs.min()!, ys.max()! - ys.min()!)
		let longSide = max(width, height)
		guard longSide > 0 else { return nil }

		// Stretching a line to a square box would turn every swipe into a diagonal.
		let isLine = min(width, height) / longSide < Self.lineRatio
		let (scaleX, scaleY) = isLine ? (longSide, longSide) : (width, height)
		let count = Double(points.count)
		let (centerX, centerY) = (xs.reduce(0, +) / count, ys.reduce(0, +) / count)
		return points.map { CGPoint(x: ($0.x - centerX) / scaleX, y: ($0.y - centerY) / scaleY) }
	}

	private func resampled(_ stroke: [CGPoint]) -> [CGPoint]? {
		guard stroke.count > 1 else { return nil }

		let lengths = zip(stroke, stroke.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
		let total = lengths.reduce(0, +)
		guard total.isFinite, total > 0 else { return nil }

		var (segment, walked) = (0, 0.0)
		return (0..<Self.pointCount).map { index in
			let target = total * Double(index) / Double(Self.pointCount - 1)
			while segment < lengths.count - 1, walked + lengths[segment] < target {
				walked += lengths[segment]
				segment += 1
			}
			let (from, to) = (stroke[segment], stroke[segment + 1])
			let part = lengths[segment] > 0 ? min((target - walked) / lengths[segment], 1) : 0
			return CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part)
		}
	}
}
