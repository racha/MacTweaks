import XCTest
@testable import MacTweaksCore

final class PadEngineTests: XCTestCase {
	private enum Event: Equatable {
		case perform(PadAction), began(SliderAction), set(Double), scroll(Double, horizontal: Bool), step(SliderAction, Int), ended(SliderAction)
	}

	private final class Recorder: ActionPerforming, PointerControlling {
		var events: [Event] = []
		var haptics: [Haptic] = []
		var freezes: [Bool] = []
		var level: Double? = 0.5

		func perform(_ action: PadAction) { events.append(.perform(action)) }
		func sliderBegan(_ action: SliderAction) -> Double? {
			events.append(.began(action))
			return level
		}
		func sliderSet(_ action: SliderAction, level: Double) { events.append(.set(level)) }
		func sliderScroll(deltaPixels: Double, horizontal: Bool) { events.append(.scroll(deltaPixels.rounded(), horizontal: horizontal)) }
		func sliderStep(_ action: SliderAction, direction: Int) { events.append(.step(action, direction)) }
		func sliderEnded(_ action: SliderAction) { events.append(.ended(action)) }
		func feel(_ haptic: Haptic, on deviceID: Int) { haptics.append(haptic) }
		func setFrozen(_ frozen: Bool) { freezes.append(frozen) }
	}

	private let shape = Shape(name: "Line", action: .missionControl)
	private var recorder: Recorder!
	private var engine: PadEngine!
	private var now = 100.0

	private var events: [Event] { recorder.events }
	private var isFrozen: Bool { recorder.freezes.last ?? false }
	private var steps: [Int] { events.compactMap { if case .step(_, let direction) = $0 { direction } else { nil } } }
	private var levels: [Double] { events.compactMap { if case .set(let level) = $0 { level } else { nil } } }
	private var haptics: [Haptic] { recorder.haptics }
	private var strengths: [Double] { haptics.compactMap { if case .step(let strength) = $0 { strength } else { nil } } }
	private var ends: Int { events.filter { if case .ended = $0 { true } else { false } }.count }

	private let button = (x: 0.5, y: 0.9)
	private let middle = (x: 0.5, y: 0.5)

	override func setUp() {
		recorder = Recorder()
		engine = PadEngine(performer: recorder, pointer: recorder)
		engine.layout = Layout(
			name: "Test", buttons: [PadButton(action: .copy), PadButton(action: .paste), PadButton(action: .cut)],
			left: .zoom, right: .volume, bottom: .scroll, shapes: [shape]
		)
		engine.match = { _, _ in nil }
	}

	private func touch(_ points: (x: Double, y: Double)..., device: Int = 0, id: Int = 0, after delay: Double = 0.01) {
		now += delay
		let touches = points.enumerated().map { TouchPoint(id: id + $0.offset, x: $0.element.x, y: $0.element.y) }
		engine.touches(TouchFrame(deviceID: device, time: now, aspect: 1.6, touches: touches))
	}

	private func lift(device: Int = 0, after delay: Double = 0.01) {
		now += delay
		engine.touches(TouchFrame(deviceID: device, time: now))
	}

	private func click(after delay: Double = 0.01) -> [ClickDecision] {
		now += delay
		return [engine.mouseDown(time: now), engine.mouseUp(time: now + 0.01)]
	}

	/// Moves in steps as small as a real finger's, from the last of `path` to the next.
	private func slide(_ path: (x: Double, y: Double)...) {
		for (from, to) in zip(path, path.dropFirst()) {
			for step in 0...100 { touch((from.x + (to.x - from.x) * Double(step) / 100, from.y + (to.y - from.y) * Double(step) / 100)) }
		}
	}

	private func drawLine() {
		for step in 0...10 { touch((0.3 + Double(step) * 0.03, 0.5)) }
	}

	private func hold() { engine.keyChanged(held: true) }

	// MARK: Key

	func testNothingHappensWithoutTheKey() {
		for (x, y) in [button, middle, (0.05, 0.4), (0.95, 0.4), (0.5, 0.05)] {
			touch((x, y))
			XCTAssertEqual(click(), [.passThrough, .passThrough])
			touch((x, y + 0.1))
			lift()
			XCTAssertEqual(click(), [.passThrough, .passThrough])
		}
		XCTAssertEqual(events, [])
		XCTAssertEqual(recorder.freezes, [])
	}

	func testPointerIsFrozenOnlyWhileHeld() {
		hold()
		hold()
		engine.keyChanged(held: false)
		engine.keyChanged(held: false)
		XCTAssertEqual(recorder.freezes, [true, false])
	}

	func testFingerAlreadyDownBelongsToTheMac() {
		touch((0.95, 0.3))
		hold()
		XCTAssertFalse(isFrozen)
		touch((0.95, 0.6))
		XCTAssertEqual(click(), [.passThrough, .passThrough])
		XCTAssertNil(engine.state.zone)
		lift()
		XCTAssertTrue(isFrozen)
		XCTAssertEqual(events, [])

		touch((0.95, 0.3))
		XCTAssertEqual(events, [.began(.volume)])
	}

	func testReleasingTheKeyMidSlideEndsItOnceAndThePadStaysOffUntilTheLift() {
		hold()
		touch((0.95, 0.3))
		engine.keyChanged(held: false)
		XCTAssertFalse(isFrozen)
		hold()
		touch((0.95, 0.6))
		engine.keyChanged(held: false)
		lift()
		XCTAssertEqual(events, [.began(.volume), .ended(.volume)])
		XCTAssertEqual(recorder.freezes, [true, false])
	}

	func testReleasingTheKeyDropsButtonAndStroke() {
		hold()
		touch(button)
		engine.keyChanged(held: false)
		lift()
		hold()
		drawLine()
		engine.keyChanged(held: false)
		lift()
		XCTAssertEqual(events, [])
		XCTAssertNil(engine.state.result)
	}

	// MARK: Fingers and devices

	func testSecondFingerSuspendsUntilAllLift() {
		hold()
		touch((0.95, 0.3))
		touch((0.95, 0.3), (0.5, 0.5))
		XCTAssertFalse(isFrozen)
		XCTAssertEqual(click(), [.passThrough, .passThrough])
		touch((0.95, 0.6))
		XCTAssertFalse(isFrozen)
		XCTAssertEqual(click(), [.passThrough, .passThrough])
		lift()
		XCTAssertTrue(isFrozen)
		XCTAssertEqual(events, [.began(.volume), .ended(.volume)])
	}

	func testTwoFingerGestureFiresNothing() {
		hold()
		touch((0.4, 0.9), (0.6, 0.9))
		XCTAssertFalse(isFrozen)
		touch((0.4, 0.4), (0.6, 0.4))
		touch((0.4, 0.3))
		lift()
		XCTAssertEqual(events, [])
		XCTAssertEqual(click(), [.passThrough, .passThrough])
	}

	func testSecondDeviceIsIgnoredWhileTheFirstIsUsed() {
		hold()
		touch((0.95, 0.3))
		touch(button, device: 1)
		XCTAssertEqual(engine.state.zone, .slider(.right))
		XCTAssertTrue(isFrozen)
		lift()
		XCTAssertFalse(isFrozen, "the other device's finger is the Mac's")
		lift(device: 1)
		XCTAssertTrue(isFrozen)
		XCTAssertEqual(events, [.began(.volume), .ended(.volume)])

		touch(button, device: 1)
		lift(device: 1)
		XCTAssertEqual(events.last, .perform(.paste))
	}

	func testFingerReplacedBetweenFramesCountsAsLiftAndNewTouch() {
		hold()
		touch((0.1, 0.9), id: 1)
		touch((0.9, 0.9), id: 2)
		lift()
		XCTAssertEqual(events, [.perform(.copy), .perform(.cut)])
	}

	func testZoneIsLockedAtTouchDown() {
		hold()
		touch((0.95, 0.3))
		touch((0.5, 0.5))
		XCTAssertEqual(engine.state.zone, .slider(.right))
	}

	// MARK: Parts that are off

	func testPartThatIsOffBelongsToTheMac() {
		engine.layout.right = nil
		engine.layout.buttonsEnabled = false
		engine.layout.drawEnabled = false
		hold()
		for point in [button, middle, (0.95, 0.3)] {
			XCTAssertTrue(isFrozen)
			touch(point)
			XCTAssertFalse(isFrozen)
			XCTAssertEqual(click(), [.passThrough, .passThrough])
			touch((0.05, 0.3))
			lift()
			XCTAssertEqual(click(), [.passThrough, .passThrough])
		}
		XCTAssertEqual(events, [])
	}

	// MARK: Buttons

	func testButtonFiresOnceOnLift() {
		hold()
		touch(button)
		XCTAssertEqual(engine.state.pressedButton, 1)
		touch((0.52, 0.9))
		XCTAssertEqual(events, [])
		lift()
		XCTAssertEqual(events, [.perform(.paste)])
		XCTAssertNil(engine.state.pressedButton)
	}

	func testSlidingRunsOnlyTheButtonUnderTheFingerOnLift() {
		hold()
		slide((0.1, 0.9), (0.9, 0.9))
		XCTAssertEqual(events, [])
		XCTAssertEqual(engine.state.zone, .button(2))
		XCTAssertEqual(engine.state.pressedButton, 2)
		lift()
		XCTAssertEqual(events, [.perform(.cut)])
		XCTAssertEqual(haptics, [.select, .select, .select, .confirm])
		XCTAssertEqual(click(), [.swallow, .swallow])
		XCTAssertEqual(events.count, 1)
	}

	func testMovingIntoTheMiddleCancels() {
		hold()
		slide(button, middle)
		XCTAssertEqual(engine.state.zone, .button(1))
		XCTAssertNil(engine.state.pressedButton)
		lift()
		XCTAssertEqual(events, [])
		XCTAssertEqual(haptics, [.select, .cancel])
		XCTAssertNil(engine.state.result)
	}

	func testMovingBackUpChoosesAgain() {
		hold()
		slide(button, middle, (0.9, 0.5), (0.9, 0.9))
		XCTAssertEqual(engine.state.pressedButton, 2)
		lift()
		XCTAssertEqual(events, [.perform(.cut)])
		XCTAssertEqual(haptics, [.select, .cancel, .select, .confirm])
	}

	func testRestingOnABorderOrTheEdgeDoesNotFlicker() {
		hold()
		touch((0.33, 0.9))
		for _ in 0..<5 {
			touch((0.342, 0.9))
			XCTAssertEqual(engine.state.pressedButton, 0)
			touch((0.325, 0.9))
		}
		touch((0.345, 0.9))
		XCTAssertEqual(engine.state.pressedButton, 1)
		touch((0.325, 0.9))
		XCTAssertEqual(engine.state.pressedButton, 1)
		XCTAssertEqual(haptics, [.select, .select])

		for y in [0.79, 0.75, 0.79, 0.75] { touch((0.5, y)) }
		XCTAssertEqual(haptics, [.select, .select])
		for y in [0.73, 0.77, 0.73, 0.77] { touch((0.5, y)) }
		XCTAssertNil(engine.state.pressedButton)
		XCTAssertEqual(haptics, [.select, .select, .cancel])
		touch((0.5, 0.79))
		XCTAssertEqual(haptics, [.select, .select, .cancel, .select])
	}

	func testLongRestThenLiftRuns() {
		hold()
		touch(button)
		lift(after: 5)
		XCTAssertEqual(events, [.perform(.paste)])
	}

	func testTouchFromElsewhereNeverChoosesAButton() {
		hold()
		for start in [middle, (0.95, 0.4), (0.5, 0.05)] {
			touch(start)
			touch(button)
			XCTAssertNil(engine.state.pressedButton)
			lift()
		}
		XCTAssertFalse(events.contains { if case .perform = $0 { true } else { false } })
	}

	func testSecondFingerOrKeyUpWhileBrowsingRunsNothing() {
		hold()
		touch(button)
		touch(button, (0.9, 0.9))
		touch(button)
		lift()
		touch(button)
		XCTAssertEqual(engine.mouseDown(time: now), .swallow)
		engine.keyChanged(held: false)
		XCTAssertEqual(engine.mouseUp(time: now), .swallow)
		lift()
		XCTAssertEqual(events, [])
		XCTAssertEqual(haptics, [.select, .select])
	}

	func testTapToClickFiresOnceWhicheverComesFirst() {
		hold()
		touch(button)
		XCTAssertEqual(click(), [.swallow, .swallow])
		lift()
		XCTAssertEqual(events, [.perform(.paste)])

		now += 1
		touch(button)
		lift()
		XCTAssertEqual(click(after: 0.25), [.swallow, .swallow])
		XCTAssertEqual(events, [.perform(.paste), .perform(.paste)])
		XCTAssertEqual(click(after: 0.1), [.passThrough, .passThrough])
	}

	func testPhysicalPressFiresOnceEvenAfterRestingAndPressingAgain() {
		hold()
		touch(button)
		XCTAssertEqual(click(after: 2), [.swallow, .swallow])
		XCTAssertEqual(click(), [.swallow, .swallow])
		lift()
		XCTAssertEqual(events, [.perform(.paste)])
	}

	func testPhysicalPressRunsTheChosenButtonOnRelease() {
		hold()
		touch((0.1, 0.9))
		XCTAssertEqual(engine.mouseDown(time: now), .swallow)
		XCTAssertEqual(events, [])
		slide((0.1, 0.9), (0.9, 0.9))
		XCTAssertEqual(events, [])
		XCTAssertEqual(engine.mouseUp(time: now), .swallow)
		XCTAssertEqual(events, [.perform(.cut)])
		lift()
		XCTAssertEqual(events, [.perform(.cut)])
		XCTAssertEqual(haptics, [.select, .select, .select], "the trackpad already clicked")
	}

	func testCancelledPressRunsNothing() {
		hold()
		touch(button)
		XCTAssertEqual(engine.mouseDown(time: now), .swallow)
		slide(button, middle)
		XCTAssertEqual(engine.mouseUp(time: now), .swallow)
		lift()
		XCTAssertEqual(events, [])
	}

	func testSlidingOnAfterAPressArmsTheNextButton() {
		hold()
		touch(button)
		XCTAssertEqual(click(), [.swallow, .swallow])
		touch((0.9, 0.9))
		lift()
		XCTAssertEqual(events, [.perform(.paste), .perform(.cut)])
	}

	func testLiftBetweenDownAndUpRunsOnce() {
		hold()
		touch(button)
		XCTAssertEqual(engine.mouseDown(time: now), .swallow)
		lift()
		touch((0.9, 0.9))
		XCTAssertEqual(engine.mouseUp(time: now), .swallow)
		XCTAssertEqual(events, [.perform(.paste)], "the up belongs to the earlier touch")
		lift()
		XCTAssertEqual(events, [.perform(.paste), .perform(.cut)])
	}

	// MARK: Sliders

	func testLevelIsRelativeToWhereTheFingerLands() {
		hold()
		touch((0.95, 0.2))
		XCTAssertEqual(engine.state.sliderLevel, 0.5)
		touch((0.95, 0.2 + 0.78 / 4))
		XCTAssertEqual(levels[0], 0.75, accuracy: 1e-9)
		XCTAssertEqual(engine.state.sliderLevel ?? 0, 0.75, accuracy: 1e-9)
		XCTAssertEqual(haptics.count, 2, "one for landing, one for the move")
		XCTAssertEqual(strengths[0], 0.75, accuracy: 1e-9)
		lift()
		XCTAssertEqual(ends, 1)
	}

	func testLevelStepsFollowTheLevelAndEndInOneLimit() {
		recorder.level = 0.2
		hold()
		let (bottom, top) = ((x: 0.95, y: 0.05), (x: 0.95, y: 0.05 + 0.78 * 0.8))
		slide(bottom, (0.95, 0.77))
		XCTAssertEqual(haptics.first, .texture)
		XCTAssertEqual(haptics.last, .limit)
		XCTAssertEqual(haptics.count, 17, "landing, 15 steps and the end")
		XCTAssertEqual(strengths.count, 15)
		XCTAssertEqual(strengths, strengths.sorted())
		XCTAssertEqual(strengths.last ?? 0, 0.95, accuracy: 0.02)

		for offset in [0.0, -0.001, 0.001, -0.001, 0.001] { touch((0.95, top.y + offset)) }
		XCTAssertEqual(haptics.count, 17, "resting on the end")

		recorder.haptics = []
		slide(top, bottom)
		XCTAssertFalse(haptics.contains(.limit))
		XCTAssertEqual(strengths.count, 16)
		XCTAssertEqual(strengths, strengths.sorted(by: >))
		slide(bottom, top)
		XCTAssertEqual(haptics.filter { $0 == .limit }.count, 1, "again after leaving the end")
	}

	func testLevelThatStartsAtTheEndHasNoLimit() {
		recorder.level = 1
		hold()
		slide((0.95, 0.2), (0.95, 0.5))
		XCTAssertEqual(haptics, [.texture])
	}

	func testLevelIgnoresTinyChangesAndStopsAtTheEnds() {
		hold()
		touch((0.95, 0.2))
		touch((0.95, 0.203))
		XCTAssertEqual(levels, [])
		touch((0.95, 0.204))
		XCTAssertEqual(levels.count, 1)
		touch((0.95, 0.2 + 0.78 * 0.498))
		touch((0.95, 0.2 + 0.78 * 0.5001))
		XCTAssertEqual(levels.last, 1)
		touch((0.95, 0.77))
		XCTAssertEqual(levels.count, 3)
	}

	func testRestingOnANotchDoesNotChatter() {
		hold()
		touch((0.95, 0.2))
		let notch = 0.2 + 0.78 / 20
		for offset in [0.0, -0.001, 0.001, -0.001, 0.001] { touch((0.95, notch + offset)) }
		XCTAssertEqual(strengths.count, 1)
	}

	func testUnknownLevelStepsInSixteenths() {
		recorder.level = nil
		hold()
		touch((0.95, 0.2))
		XCTAssertNil(engine.state.sliderLevel)
		touch((0.95, 0.2 + 2.0 / 16))
		touch((0.95, 0.2 + 1.0 / 16))
		XCTAssertEqual(events, [.began(.volume), .step(.volume, 1), .step(.volume, 1), .step(.volume, -1)])
		XCTAssertEqual(strengths.count, 2)
	}

	func testSteppedSlider() {
		hold()
		touch((0.05, 0.3))
		touch((0.05, 0.37))
		XCTAssertEqual(steps, [])
		touch((0.05, 0.38))
		touch((0.05, 0.54))
		XCTAssertEqual(steps, [1, 1, 1])
		XCTAssertEqual(engine.state.sliderSteps, 3)
		touch((0.05, 0.46))
		XCTAssertEqual(steps, [1, 1, 1, -1])
		XCTAssertEqual(engine.state.sliderSteps, 2)
		XCTAssertNil(engine.state.sliderLevel)
		lift()
		XCTAssertEqual(ends, 1)
	}

	func testStepsGetStrongerAwayFromWhereTheFingerLanded() {
		hold()
		slide((0.05, 0.1), (0.05, 0.75))
		XCTAssertEqual(haptics.first, .texture)
		XCTAssertEqual(strengths.count, 8)
		XCTAssertEqual(strengths, strengths.sorted())
		XCTAssertEqual(strengths[0], 0.16, accuracy: 0.02)
		XCTAssertEqual(strengths.last, 1)
		slide((0.05, 0.75), (0.05, 0.3))
		XCTAssertLessThan(strengths.last ?? 1, 0.5)
	}

	func testPlaybackHasTextureBetweenItsJumps() {
		engine.layout.bottom = .trackPosition
		hold()
		slide((0.2, 0.05), (0.379, 0.05))
		XCTAssertEqual(steps, [1, 1])
		XCTAssertEqual(strengths, [0.4, 0.4])
		XCTAssertEqual(haptics.filter { $0 == .texture }.count, 1 + 11, "landing, then every 0.015")
	}

	func testScrollHasTexture() {
		hold()
		slide((0.2, 0.05), (0.51, 0.05))
		XCTAssertEqual(haptics, Array(repeating: .texture, count: 1 + 10))
		for offset in [0.0, -0.001, 0.001, -0.001] { touch((0.51 + offset, 0.05)) }
		XCTAssertEqual(haptics.count, 11)
	}

	func testScrollFollowsTheFinger() {
		engine.layout.left = .scroll
		hold()
		touch((0.5, 0.1))
		touch((0.6, 0.1))
		touch((0.55, 0.1))
		lift()
		touch((0.05, 0.3))
		touch((0.05, 0.4))
		lift()
		XCTAssertEqual(events, [
			.began(.scroll), .scroll(120, horizontal: true), .scroll(-60, horizontal: true), .ended(.scroll),
			.began(.scroll), .scroll(120, horizontal: false), .ended(.scroll),
		])
	}

	func testHapticsOff() {
		engine.hapticsEnabled = false
		hold()
		touch((0.05, 0.3))
		touch((0.05, 0.5))
		XCTAssertEqual(steps, [1, 1])
		lift()
		touch(button)
		lift()
		drawLine()
		lift()
		XCTAssertEqual(haptics, [])
	}

	func testClicksOnSlidersAreSwallowed() {
		hold()
		touch((0.95, 0.3))
		XCTAssertEqual(click(), [.swallow, .swallow])
		lift()
		XCTAssertEqual(click(), [.swallow, .swallow])
		XCTAssertEqual(ends, 1)
	}

	// MARK: Drawing

	func testMatchedStrokeRunsItsAction() {
		var seen: [CGPoint] = []
		engine.match = { stroke, shapes in
			seen = stroke
			return StrokeMatch(shapeID: shapes[0].id, score: 1)
		}
		hold()
		drawLine()
		XCTAssertEqual(engine.state.stroke.count, 11)
		lift()
		XCTAssertEqual(events, [.perform(.missionControl)])
		XCTAssertEqual(seen.first?.x ?? 0, 0.48, accuracy: 1e-9)
		XCTAssertEqual(seen.last?.x ?? 0, 0.96, accuracy: 1e-9)
		XCTAssertEqual(engine.state.result, .matched(shape: "Line", action: .missionControl))
		XCTAssertEqual(click(), [.swallow, .swallow])
	}

	func testDrawingHaptics() {
		hold()
		touch(middle)
		touch((0.52, 0.5))
		lift()
		XCTAssertEqual(haptics, [], "not a stroke yet")

		drawLine() // 0.48 long, in ten moves of 0.048
		XCTAssertEqual(haptics, Array(repeating: .texture, count: 8))
		lift()
		XCTAssertEqual(haptics.last, .failure)

		engine.match = { _, shapes in StrokeMatch(shapeID: shapes[0].id, score: 1) }
		drawLine()
		lift()
		XCTAssertEqual(haptics.last, .success)

		engine.strokeCapture = { _ in }
		drawLine()
		lift()
		XCTAssertEqual(haptics.last, .confirm)
		XCTAssertEqual(haptics.filter { $0 != .texture }, [.failure, .success, .confirm])
	}

	func testSpacingChangesHowOftenTheVolumeIsFelt() {
		hold()
		for (spacing, count) in [(-2, 4), (0, 8), (2, 16)] {
			engine.hapticSpacing = spacing
			recorder.haptics = []
			slide((0.95, 0.2), (0.95, 0.2 + 0.78 * 0.41))
			lift()
			XCTAssertEqual(strengths.count, count, "spacing \(spacing)")
		}
	}

	func testSpacingWaitsForTheNextTouch() {
		hold()
		touch((0.95, 0.2))
		engine.hapticSpacing = 2
		slide((0.95, 0.2), (0.95, 0.2 + 0.78 * 0.41))
		XCTAssertEqual(strengths.count, 8)
	}

	func testSpacingLeavesActionsAndEndsAlone() {
		hold()
		for spacing in Config.hapticRange {
			engine.hapticSpacing = spacing
			recorder.haptics = []
			recorder.events = []
			slide((0.05, 0.1), (0.05, 0.75))
			lift()
			XCTAssertEqual(steps.count, 8)
			XCTAssertEqual(strengths.count, 8, "spacing \(spacing)")

			recorder.haptics = []
			slide((0.95, 0.2), (0.95, 0.2 + 0.78 * 0.5), (0.95, 0.2 + 0.78 * 0.44), (0.95, 0.2 + 0.78 * 0.5))
			slide((0.95, 0.2 + 0.78 * 0.5), (0.95, 0.2 + 0.78 * 0.47), (0.95, 0.2 + 0.78 * 0.5))
			lift()
			XCTAssertEqual(haptics.filter { $0 == .limit }.count, 2, "spacing \(spacing)")
		}
	}

	func testDrawingIsNotFeltBeforeItIsAStroke() {
		engine.hapticSpacing = 2
		hold()
		touch((0.5, 0.5))
		for y in [0.51, 0.52, 0.53, 0.539] { touch((0.5, y)) }
		XCTAssertEqual(haptics, [])
		touch((0.5, 0.545))
		XCTAssertEqual(haptics, [.texture])
	}

	func testOneHapticPerFrame() {
		hold()
		touch((0.1, 0.9), id: 1)
		touch((0.9, 0.9), id: 2)
		XCTAssertEqual(haptics, [.select, .confirm], "the lift outranks the landing")
		lift()

		recorder.haptics = []
		touch((0.05, 0.1))
		touch((0.05, 0.75))
		XCTAssertEqual(steps.count, 8)
		XCTAssertEqual(haptics, [.texture, .step(1)])
	}

	func testResultStaysUntilTheNextTouchOrKeyUp() {
		hold()
		drawLine()
		lift()
		XCTAssertEqual(engine.state.result, .noMatch)
		XCTAssertEqual(engine.state.stroke, [])
		XCTAssertEqual(events, [])
		touch(middle)
		XCTAssertNil(engine.state.result)
		lift()

		drawLine()
		lift()
		engine.keyChanged(held: false)
		XCTAssertNil(engine.state.result)
	}

	func testClickDuringAStrokeIsSwallowed() {
		hold()
		drawLine()
		XCTAssertEqual(click(), [.swallow, .swallow])
		lift()
		XCTAssertEqual(engine.state.result, .noMatch)
	}

	func testStillTapInTheMiddleIsAPlainClick() {
		hold()
		touch(middle)
		XCTAssertEqual(click(), [.passThroughPlain, .passThroughPlain])
		lift()

		touch(middle)
		lift()
		XCTAssertEqual(click(), [.passThroughPlain, .passThroughPlain], "the click can also come after the lift")
		XCTAssertEqual(events, [])
		XCTAssertNil(engine.state.result)
		XCTAssertTrue(isFrozen)
	}

	func testPressAndDragInTheMiddleIsTheMacs() {
		hold()
		touch(middle)
		// A long rest with sensor noise is still a still finger.
		for index in 0..<500 { touch((0.5 + (index.isMultiple(of: 2) ? 0.001 : 0), 0.5)) }
		XCTAssertEqual(engine.mouseDown(time: now), .passThroughPlain)
		XCTAssertFalse(isFrozen)
		drawLine()
		XCTAssertFalse(isFrozen)
		XCTAssertEqual(engine.mouseUp(time: now), .passThroughPlain)
		XCTAssertFalse(isFrozen, "until the finger lifts")
		lift()
		XCTAssertTrue(isFrozen)
		XCTAssertNil(engine.state.result)
	}

	// MARK: Click pairs

	func testUpGetsTheDecisionOfItsDown() {
		hold()
		touch(button)
		XCTAssertEqual(engine.mouseDown(time: now), .swallow)
		engine.keyChanged(held: false)
		lift()
		XCTAssertEqual(engine.mouseUp(time: now), .swallow)
		XCTAssertEqual(engine.mouseUp(time: now), .passThrough, "no known down")

		hold()
		touch(middle)
		XCTAssertEqual(engine.mouseDown(time: now), .passThroughPlain)
		engine.keyChanged(held: false)
		engine.layout = .everything
		XCTAssertEqual(engine.mouseUp(time: now), .passThroughPlain)
	}

	func testDragStartedBeforeTheKeyKeepsThePointerFree() {
		XCTAssertEqual(engine.mouseDown(time: now), .passThrough)
		hold()
		XCTAssertEqual(recorder.freezes, [])
		XCTAssertEqual(engine.mouseUp(time: now), .passThrough)
		XCTAssertTrue(isFrozen)
	}

	// MARK: Layout changes

	func testNewLayoutWaitsForTheLift() {
		hold()
		touch(button)
		engine.layout = Layout(name: "Other", buttons: [PadButton(action: .undo)])
		XCTAssertEqual(engine.state.layoutName, "Test")
		lift()
		XCTAssertEqual(events, [.perform(.paste)])
		XCTAssertEqual(engine.state.layoutName, "Other")
		touch(button)
		lift()
		XCTAssertEqual(events.last, .perform(.undo))
	}

	func testLayoutChangedWithTheKeyUpAppliesAtOnce() {
		touch(middle)
		engine.layout = Layout(name: "Other")
		hold()
		XCTAssertEqual(engine.state.layoutName, "Other")
	}

	// MARK: Teaching

	func testTeachModeOnlyCapturesStrokes() {
		var strokes: [[CGPoint]] = []
		engine.match = { _, shapes in StrokeMatch(shapeID: shapes[0].id, score: 1) }
		engine.layout.drawEnabled = false
		engine.strokeCapture = { strokes.append($0) }
		hold()
		touch(button)
		XCTAssertEqual(click(), [.swallow, .swallow])
		lift()
		touch((0.95, 0.3))
		XCTAssertEqual(click(), [.swallow, .swallow])
		touch((0.95, 0.6))
		lift()
		drawLine()
		lift()
		XCTAssertEqual(events, [])
		XCTAssertEqual(strokes.map(\.count), [11])
		XCTAssertEqual(haptics.filter { $0 != .texture }, [.confirm], "nothing for buttons")
		XCTAssertNil(engine.state.result)
	}

	func testChangingTeachModeMidTouchDropsTheTouch() {
		engine.match = { _, shapes in StrokeMatch(shapeID: shapes[0].id, score: 1) }
		hold()
		touch((0.95, 0.3))
		engine.strokeCapture = { _ in XCTFail("not a stroke") }
		XCTAssertEqual(ends, 1)
		touch((0.95, 0.6))
		lift()
		XCTAssertEqual(ends, 1)

		drawLine()
		engine.strokeCapture = nil
		lift()
		XCTAssertEqual(events, [.began(.volume), .ended(.volume)])
	}

	// MARK: State

	func testStateChangesAreReportedOnce() {
		var states: [PadState] = []
		engine.onStateChange = { states.append($0) }
		hold()
		touch(middle)
		touch(middle)
		lift()
		lift()
		engine.keyChanged(held: false)
		XCTAssertEqual(states.map(\.held), [true, true, true, false])
		XCTAssertEqual(states[1].finger, CGPoint(x: 0.5, y: 0.5))
		XCTAssertEqual(states[1].zone, .draw)
		XCTAssertEqual(states[2], states[0])
	}

	// MARK: Activation-key flags

	func testRemovingTheActivationKeyFromFlags() {
		let (leftCommand, rightCommand, command, shift): (UInt64, UInt64, UInt64, UInt64) = (0x8, 0x10, 0x100000, 0x20002)
		let key = ActivationKey()
		XCTAssertEqual(key.removed(from: command | rightCommand | shift), shift)
		XCTAssertEqual(key.removed(from: command | rightCommand | leftCommand), command | leftCommand)

		let either = ActivationKey(keys: [ModifierKey(kind: .command), ModifierKey(kind: .fn)])
		XCTAssertEqual(either.removed(from: command | rightCommand | leftCommand | 0x800000 | shift), shift)
	}

	func testHeldKeyCheckForgivesMissingSideBits() {
		let key = ActivationKey()
		XCTAssertTrue(key.mayBeDown(rawFlags: 0x100010))
		XCTAssertTrue(key.mayBeDown(rawFlags: 0x100000))
		XCTAssertFalse(key.mayBeDown(rawFlags: 0x100008))
		XCTAssertFalse(key.mayBeDown(rawFlags: 0))
	}
}
