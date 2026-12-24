import CoreGraphics

/// Ready-made shapes. Points use the pad's axes: origin bottom-left, y up.
public enum BuiltInShapes {
	public static let all = [
		// ponytail: a circle started at the side may miss; upgrade = cyclic-shift matching for closed strokes.
		Shape(name: "Circle", action: .missionControl, samples: circleSamples()),
		Shape(name: "Tick", action: .copy, samples: [0.25, 0.35, 0.45].map { path((0, 0.45), ($0, 0), (1, 1)) }),
		Shape(name: "Z", action: .undo, samples: [0, 0.12, -0.12].map { path((0, 1), (1, 1 - $0), (0, $0), (1, 0)) }),
		Shape(name: "Swipe up", action: .newTab, samples: swipe(dx: 0, dy: 1)),
		Shape(name: "Swipe down", action: .minimize, samples: swipe(dx: 0, dy: -1)),
		Shape(name: "Swipe left", action: .back, samples: swipe(dx: -1, dy: 0)),
		Shape(name: "Swipe right", action: .forward, samples: swipe(dx: 1, dy: 0)),
		Shape(name: "V", action: .paste, samples: [0.42, 0.5, 0.58].map { path((0, 1), ($0, 0), (1, 1)) }),
		Shape(name: "Caret", action: .spotlight, samples: [0.42, 0.5, 0.58].map { path((0, 0), ($0, 1), (1, 0)) }),
		Shape(name: "Triangle", action: .playPause, samples: triangleSamples()),
	]

	private static func path(_ points: (Double, Double)...) -> [CGPoint] { points.map { CGPoint(x: $0.0, y: $0.1) } }

	/// Straight, and bent slightly to each side.
	private static func swipe(dx: Double, dy: Double) -> [[CGPoint]] {
		[0, 0.08, -0.08].map { bend in path((0, 0), (dx / 2 - dy * bend, dy / 2 + dx * bend), (dx, dy)) }
	}

	/// Both directions, starting at each corner.
	private static func triangleSamples() -> [[CGPoint]] {
		let corners = path((0.5, 1), (1, 0), (0, 0))
		return corners.indices.flatMap { start in
			let clockwise = (0...3).map { corners[(start + $0) % 3] }
			return [clockwise, clockwise.reversed()]
		}
	}
}
