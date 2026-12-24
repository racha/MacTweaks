import CoreGraphics
import XCTest
@testable import MacTweaksCore

/// SplitMix64, so every run draws the same strokes.
private struct SeededGenerator: RandomNumberGenerator {
	var state: UInt64

	mutating func next() -> UInt64 {
		state &+= 0x9E37_79B9_7F4A_7C15
		var z = state
		z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
		z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
		return z ^ (z >> 31)
	}
}

final class StrokeRecognizerTests: XCTestCase {
	private let recognizer = StrokeRecognizer()
	private let shapes = BuiltInShapes.all
	private var random = SeededGenerator(state: 42)

	private func shape(_ name: String) throws -> Shape { try XCTUnwrap(shapes.first { $0.name == name }) }

	/// A hand-drawn version of a sample: other point count, uneven spacing, rotated, scaled, moved and shaky.
	private func drawn(_ sample: [CGPoint], jitter: Double = 0.015) -> [CGPoint] {
		let lengths = zip(sample, sample.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
		let total = lengths.reduce(0, +)
		let stops = [0] + (0..<Int.random(in: 20...110, using: &random)).map { _ in Double.random(in: 0...total, using: &random) }.sorted() + [total]
		let angle = Double.random(in: -10...10, using: &random) * .pi / 180
		let scale = Double.random(in: 0.5...2, using: &random)
		return stops.map { stop in
			var (segment, rest) = (0, stop)
			while segment < lengths.count - 1, rest > lengths[segment] {
				rest -= lengths[segment]
				segment += 1
			}
			let (from, to, part) = (sample[segment], sample[segment + 1], rest / lengths[segment])
			let x = from.x + (to.x - from.x) * part + Double.random(in: -jitter...jitter, using: &random)
			let y = from.y + (to.y - from.y) * part + Double.random(in: -jitter...jitter, using: &random)
			return CGPoint(x: 3 + scale * (x * cos(angle) - y * sin(angle)), y: scale * (x * sin(angle) + y * cos(angle)) - 1)
		}
	}

	/// Smooth wandering through random points.
	private func scribble() -> [CGPoint] {
		let anchors = (0..<Int.random(in: 5...10, using: &random)).map { _ in
			CGPoint(x: Double.random(in: 0...1, using: &random), y: Double.random(in: 0...1, using: &random))
		}
		return zip(anchors, anchors.dropFirst()).flatMap { from, to in
			(0..<12).map { step in
				let part = (1 - cos(Double(step) / 12 * .pi)) / 2
				return CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part)
			}
		}
	}

	func testBuiltInShapesAreComplete() {
		XCTAssertEqual(shapes.map(\.name), ["Circle", "Tick", "Z", "Swipe up", "Swipe down", "Swipe left", "Swipe right", "V", "Caret", "Triangle"])
		XCTAssertEqual(Set(shapes.map(\.id)).count, shapes.count)
		XCTAssertTrue(shapes.allSatisfy { $0.samples.count >= 3 && $0.action != .none })
	}

	func testDrawnShapesMatchThemselves() {
		let strokes = 100
		for shape in shapes {
			let results = (0..<strokes).map { recognizer.match(drawn(shape.samples[$0 % shape.samples.count]), in: shapes)?.shapeID }
			let accepted = results.filter { $0 == shape.id }.count
			print("recognizer: \(shape.name) accepted \(accepted)/\(strokes), wrong \(results.filter { $0 != nil && $0 != shape.id }.count)")
			XCTAssertGreaterThanOrEqual(Double(accepted) / Double(strokes), 0.95, shape.name)
			XCTAssertTrue(results.allSatisfy { $0 == nil || $0 == shape.id }, shape.name)
		}
	}

	func testScribblesDoNotMatch() {
		let strokes = 400
		let matches = (0..<strokes).compactMap { _ in recognizer.match(scribble(), in: shapes) }
		let names = Dictionary(grouping: matches) { match in shapes.first { $0.id == match.shapeID }!.name }.mapValues(\.count)
		print("recognizer: scribbles accepted \(matches.count)/\(strokes) \(names)")
		XCTAssertLessThanOrEqual(Double(matches.count) / Double(strokes), 0.02)
	}

	func testDirectionMatters() throws {
		for (drawnName, otherName) in [("Swipe up", "Swipe right"), ("Swipe up", "Swipe down"), ("Swipe left", "Swipe right"), ("V", "Caret")] {
			let (one, other) = (try shape(drawnName), try shape(otherName))
			for _ in 0..<50 {
				XCTAssertNil(recognizer.match(drawn(one.samples[0]), in: [other]), "\(drawnName) as \(otherName)")
				XCTAssertNil(recognizer.match(drawn(other.samples[0]), in: [one]), "\(otherName) as \(drawnName)")
			}
		}
		let up = try shape("Swipe up")
		XCTAssertEqual(recognizer.match(up.samples[0].reversed(), in: shapes)?.shapeID, try shape("Swipe down").id)
	}

	func testTwoEquallyCloseShapesAreNotClear() throws {
		let circle = try shape("Circle")
		var twin = circle
		twin.id = UUID()
		XCTAssertNotNil(recognizer.match(circle.samples[0], in: [circle]))
		XCTAssertNil(recognizer.match(circle.samples[0], in: [circle, twin]))
	}

	func testConflict() throws {
		let circle = try shape("Circle")
		XCTAssertEqual(recognizer.conflict(samples: [try shape("Z").samples[0], drawn(circle.samples[1])], with: shapes.filter { $0.name != "Z" })?.id, circle.id)
		XCTAssertNil(recognizer.conflict(samples: circle.samples, with: shapes.filter { $0.id != circle.id }))
		XCTAssertNil(recognizer.conflict(samples: [], with: shapes))
	}

	func testDegenerateStrokesScoreZero() throws {
		let circle = try shape("Circle")
		let good = circle.samples[0]
		let point = CGPoint(x: 0.5, y: 0.5)
		let bad: [[CGPoint]] = [
			[], [point], [point, point, point], [point, CGPoint(x: Double.nan, y: 0), point],
			[point, CGPoint(x: Double.infinity, y: 0)], [CGPoint(x: -1e308, y: 0), CGPoint(x: 1e308, y: 0)],
		]
		for stroke in bad {
			XCTAssertEqual(recognizer.score(stroke, good), 0)
			XCTAssertEqual(recognizer.score(good, stroke), 0)
			XCTAssertNil(recognizer.match(stroke, in: shapes))
			XCTAssertNil(recognizer.conflict(samples: [stroke], with: [circle, Shape(samples: [stroke])]))
		}
		XCTAssertNil(recognizer.match(good, in: []))
		XCTAssertEqual(recognizer.score(good, good), 1, accuracy: 0.02)
	}
}
