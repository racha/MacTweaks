import XCTest
@testable import MacTweaksCore

final class LiveWidgetTests: XCTestCase {
	// MARK: Activity

	private let start = ContinuousClock.now

	private func sample(_ seconds: Double, _ cores: [(UInt32, UInt32)] = [], _ traffic: [Int: (UInt64, UInt64)] = [:]) -> ActivitySample {
		ActivitySample(time: start + .seconds(seconds), cores: cores.map { .init(busy: $0.0, idle: $0.1) }, traffic: traffic.mapValues { .init(received: $0.0, sent: $0.1) })
	}

	func testRates() {
		let rates = sample(2, [(150, 150), (100, 300)], [4: (3000, 500), 5: (10, 10)]).rates(since: sample(0, [(100, 100), (100, 200)], [4: (1000, 100), 5: (10, 10)]))
		XCTAssertEqual(rates.cores, [0.5, 0])
		XCTAssertEqual(rates.cpu, 0.25)
		XCTAssertEqual(rates.down, 1000)
		XCTAssertEqual(rates.up, 200)
	}

	func testCoreCountersWrapAround() {
		XCTAssertEqual(sample(2, [(49, 200)]).rates(since: sample(0, [(.max - 50, 100)])).cpu, 0.5)
	}

	func testResetGivesNothing() {
		XCTAssertNil(sample(2, [(5, 5)]).rates(since: sample(0, [(9000, 90000)])).cpu)
		XCTAssertNil(sample(2, [], [4: (5, 900)]).rates(since: sample(0, [], [4: (1000, 800)])).down)
	}

	func testNoTimeSleepOrOtherCoresGiveNothing() {
		let old = sample(0, [(0, 0)], [4: (0, 0)])
		for seconds in [0, -1, 3600] { XCTAssertEqual(sample(Double(seconds), [(50, 50)], [4: (9, 9)]).rates(since: old), ActivityRates()) }
		XCTAssertNil(sample(2, [(0, 0)]).rates(since: old).cpu)
		XCTAssertNil(sample(2, [(50, 50), (50, 50)]).rates(since: old).cpu)
	}

	func testNewInterfaceIsNoSpike() {
		let old = sample(0, [], [4: (0, 0)])
		XCTAssertEqual(sample(2, [], [4: (200, 0), 9: (1 << 40, 0)]).rates(since: old).down, 100)
		XCTAssertNil(sample(2, [], [9: (1 << 40, 0)]).rates(since: old).down)
		XCTAssertEqual(sample(2).rates(since: old).down, 0)
	}

	// MARK: Up Next

	private let calendar = Calendar.current

	private func at(_ hour: Int, _ minute: Int = 0, day: Int = 14) -> Date { calendar.date(from: DateComponents(year: 2026, month: 5, day: day, hour: hour, minute: minute))! }

	private func next(_ events: [DayEvent], _ now: Date) -> String? { DayEvent.next(in: events, at: now, calendar: calendar)?.title }

	func testNextEvent() {
		let work = DayEvent(title: "work", start: at(9), end: at(17))
		let call = DayEvent(title: "call", start: at(11), end: at(12))
		let review = DayEvent(title: "review", start: at(11, 30), end: at(12, 30))
		let events = [review, DayEvent(title: "holiday", start: at(0), end: at(0, day: 15), isAllDay: true), call, work]
		XCTAssertEqual(next(events, at(8)), "work")
		XCTAssertEqual(next(events, at(10)), "work")
		XCTAssertEqual(next(events, at(10, 45)), "call")
		XCTAssertEqual(next(events, at(11)), "call")
		XCTAssertEqual(next(events, at(11, 30)), "review")
		XCTAssertEqual(next(events, at(12, 30)), "work")
		XCTAssertNil(next(events, at(17)))
	}

	func testNextEventAroundMidnight() {
		let party = DayEvent(title: "party", start: at(23), end: at(1, day: 15))
		let flight = DayEvent(title: "flight", start: at(0, 10, day: 15), end: at(3, day: 15))
		XCTAssertEqual(next([party, flight], at(23, 58)), "party")
		XCTAssertEqual(next([party], at(0, 30, day: 15)), "party")
		XCTAssertNil(next([flight], at(23, 58)))
		XCTAssertEqual(next([flight], at(0, day: 15)), "flight")
	}

	func testTimeText() {
		let event = DayEvent(title: "", start: at(14, 30), end: at(15))
		XCTAssertEqual(event.timeText(at: at(14, 18)), "in 12 min")
		XCTAssertEqual(event.timeText(at: at(14, 29).addingTimeInterval(30)), "in 1 min")
		XCTAssertEqual(event.timeText(at: at(14, 30)), "now")
		XCTAssertEqual(event.timeText(at: at(14, 45)), "now")
		XCTAssertEqual(event.timeText(at: at(13, 30)), event.start.formatted(date: .omitted, time: .shortened))
	}
}
