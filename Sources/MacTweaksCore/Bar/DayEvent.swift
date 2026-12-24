import Foundation

public struct DayEvent: Equatable {
	/// An event this close takes over from one that is running.
	private static let soon = 15 * 60.0
	/// Events further away show their time of day.
	private static let countdown = 60 * 60.0

	public var title: String
	public var start: Date
	public var end: Date
	public var isAllDay: Bool

	public init(title: String, start: Date, end: Date, isAllDay: Bool = false) {
		self.title = title
		self.start = start
		self.end = end
		self.isAllDay = isAllDay
	}

	public func isPast(at now: Date) -> Bool { !isAllDay && end <= now && start < now }

	public func timeText(at now: Date) -> String {
		let wait = start.timeIntervalSince(now)
		if wait <= 0 { return "now" }
		if wait < Self.countdown { return "in \(Int((wait / 60).rounded(.up))) min" }
		return start.formatted(date: .omitted, time: .shortened)
	}

	/// The event that matters now: one about to start, else the one that started last, else the next one today.
	public static func next(in events: [DayEvent], at now: Date, calendar: Calendar = .current) -> DayEvent? {
		let timed = events.filter { !$0.isAllDay && !$0.isPast(at: now) }
		let running = timed.filter { $0.start <= now }.max { $0.start < $1.start }
		let upcoming = timed.filter { $0.start > now && calendar.isDate($0.start, inSameDayAs: now) }.min { $0.start < $1.start }
		guard let running, let upcoming else { return running ?? upcoming }

		return upcoming.start.timeIntervalSince(now) <= soon ? upcoming : running
	}
}
