import CoreGraphics
import Foundation

extension Layout {
	// Computed, so every use gets fresh ids.
	public static var everything: Layout {
		Layout(
			name: "Everything",
			buttons: [
				PadButton(title: "Previous", symbol: "backward.fill", action: .previousTrack),
				PadButton(title: "Play/Pause", symbol: "playpause.fill", action: .playPause),
				PadButton(title: "Next", symbol: "forward.fill", action: .nextTrack),
			],
			left: .brightness,
			right: .volume,
			shapes: [Shape(name: "Circle", action: .missionControl, samples: circleSamples())]
		)
	}
}

/// Clockwise and counterclockwise, each starting at the top and at the bottom.
func circleSamples(pointCount: Int = 64) -> [[CGPoint]] {
	[(Double.pi / 2, -1.0), (.pi / 2, 1), (-.pi / 2, -1), (-.pi / 2, 1)].map { start, direction in
		(0..<pointCount).map { index in
			let angle = start + direction * 2 * .pi * Double(index) / Double(pointCount - 1)
			return CGPoint(x: 0.5 + 0.25 * cos(angle), y: 0.5 + 0.25 * sin(angle))
		}
	}
}
