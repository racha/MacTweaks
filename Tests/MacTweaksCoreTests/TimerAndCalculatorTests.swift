import XCTest
@testable import MacTweaksCore

final class TimerAndCalculatorTests: XCTestCase {
	private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

	// MARK: Countdown

	func testStartPauseContinueFinish() {
		var countdown = Countdown()
		XCTAssertEqual(countdown.text(at: now), "5:00")
		countdown.toggle(at: now)
		XCTAssertEqual(countdown.text(at: now + 1), "4:59")
		XCTAssertFalse(countdown.settle(at: now + 60))

		countdown.toggle(at: now + 60)
		XCTAssertEqual(countdown.state, .paused(left: 240))
		XCTAssertFalse(countdown.settle(at: now + 9999), "a pause never ends by itself")
		countdown.toggle(at: now + 1000)
		XCTAssertEqual(countdown.state, .running(end: now + 1240))

		XCTAssertFalse(countdown.settle(at: now + 1239.9))
		XCTAssertTrue(countdown.settle(at: now + 1240))
		XCTAssertFalse(countdown.settle(at: now + 1241), "ends once")
		XCTAssertEqual(countdown.state, .finished)
		XCTAssertEqual(countdown.left(at: now), 0)
		countdown.toggle(at: now + 1300)
		XCTAssertEqual(countdown.state, .idle)
	}

	func testStopKeepsTheLastLength() {
		var countdown = Countdown()
		countdown.start(1500, at: now)
		countdown.stop()
		XCTAssertEqual(countdown.state, .idle)
		countdown.toggle(at: now)
		XCTAssertEqual(countdown.state, .running(end: now + 1500))
	}

	func testRelaunch() throws {
		func relaunched(_ countdown: Countdown) throws -> Countdown { try JSONDecoder().decode(Countdown.self, from: JSONEncoder().encode(countdown)) }
		var countdown = Countdown()
		countdown.start(600, at: now)
		var restored = try relaunched(countdown)
		XCTAssertEqual(restored, countdown)
		XCTAssertFalse(restored.settle(at: now + 599))
		XCTAssertEqual(restored.text(at: now + 599), "0:01")
		XCTAssertTrue(restored.settle(at: now + 5000))
		XCTAssertEqual(try relaunched(restored).state, .finished)

		countdown.toggle(at: now + 100)
		XCTAssertEqual(try relaunched(countdown).state, .paused(left: 500))
	}

	func testClockMoved() {
		var countdown = Countdown()
		countdown.start(600, at: now)
		XCTAssertEqual(countdown.left(at: now - 3600), 600)
		XCTAssertFalse(countdown.settle(at: now - 3600))
		XCTAssertEqual(countdown.state, .running(end: now - 3000))
		XCTAssertTrue(countdown.settle(at: now + 3600))
	}

	func testTextAndTypedLengths() {
		var countdown = Countdown()
		for (length, text) in [(36000.0, "10:00 h"), (3900, "1:05 h"), (3600, "1:00 h"), (3599.0001, "59:59"), (59.5, "1:00"), (0.5, "0:01")] {
			countdown.start(length, at: now)
			XCTAssertEqual(countdown.text(at: now), text)
		}
		XCTAssertEqual(["1", " 90 ", "600"].map(Countdown.length), [60, 5400, 36000])
		for text in ["", "0", "601", "-5", "1.5", "five", "99999999999999999999"] { XCTAssertNil(Countdown.length(from: text), text) }
	}

	@MainActor
	func testEndTimer() {
		let fired = expectation(description: "at the date")
		let timer = EndTimer { fired.fulfill() }
		let stopped = EndTimer { XCTFail("was stopped") }
		stopped.set(.now + 0.05)
		stopped.set(nil)
		timer.set(.now + 0.1)
		wait(for: [fired], timeout: 2)
	}

	// MARK: Calculator

	func testSums() {
		let sums: [(String, Double)] = [
			("2+3*4", 14), ("(2+3)*4", 20), ("10-4-3", 3), ("100/10/5", 2), ("7−2×3÷6", 6), (" 1 + 2 ", 3),
			("-2^2", -4), ("(-2)^2", 4), ("2^3^2", 512), ("2^-1", 0.5), ("2*-3", -6), ("5--3", 8), ("--4", 4),
			("50%", 0.5), ("200*10%", 20), ("50%%", 0.005), ("-50%", -0.5), ("4^50%", 2),
			("1,5+1.5", 3), (".5", 0.5), ("5.", 5), ("0^0", 1),
		]
		for (text, result) in sums { XCTAssertEqual(Calculation.result(of: text) ?? .nan, result, accuracy: 1e-12, text) }
		XCTAssertEqual(Calculation.result(of: "-0")?.sign, .plus)
	}

	func testNoResult() {
		let garbage = ["", " ", "abc", "2+", "*2", "(2", "2)", "()", "2(3)", "1 2", "1.2.3", "1,000.5", ".", "%", "1e5", "0x10", "inf", "nan", "²", "٣"]
		let undefined = ["1/0", "0/0", "1/(1/0)", "0^-1", "(-8)^0.5", "9^9^9", "9999^99*0", String(repeating: "9", count: 400)]
		let deep = ["(", "-", "2^"].map { String(repeating: $0, count: 100_000) + "1" } + [String(repeating: "(", count: 200) + "1" + String(repeating: ")", count: 200)]
		for text in garbage + undefined + deep { XCTAssertNil(Calculation.result(of: text), String(text.prefix(20))) }
		XCTAssertEqual(Calculation.result(of: String(repeating: "(", count: 50) + "1" + String(repeating: ")", count: 50)), 1)
		XCTAssertEqual(Calculation.result(of: String(repeating: "1+", count: 50_000) + "1"), 50_001, "long is fine")
	}

	func testResultText() {
		let english = Locale(identifier: "en_US")
		XCTAssertEqual([0.1 + 0.2, 1234567890123, -0.5, 1e300].map { Calculation.text(of: $0, locale: english) }, ["0.3", "1234567890123", "-0.5", "1e+300"])
		XCTAssertEqual(Calculation.text(of: 1.5, locale: Locale(identifier: "sr_RS")), "1,5")
	}
}
