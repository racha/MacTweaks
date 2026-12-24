import Foundation

/// Counts down to an end date, so it goes on through sleep and relaunches.
public struct Countdown: Codable, Equatable {
	public enum State: Codable, Equatable {
		case idle, finished
		case running(end: Date)
		case paused(left: TimeInterval)
	}

	public static let minutes = 1...600

	public private(set) var state = State.idle
	/// The last chosen length.
	public private(set) var length: TimeInterval = 5 * 60

	public init() {}

	/// Reads a length typed in minutes.
	public static func length(from text: String) -> TimeInterval? {
		guard let typed = Int(text.trimmingCharacters(in: .whitespaces)), minutes.contains(typed) else { return nil }

		return TimeInterval(typed * 60)
	}

	public mutating func start(_ length: TimeInterval, at now: Date) {
		self.length = length
		state = .running(end: now + length)
	}

	public mutating func stop() { state = .idle }

	/// Starts the last length, pauses, continues or puts away a finished countdown.
	public mutating func toggle(at now: Date) {
		switch state {
		case .idle: start(length, at: now)
		case .running: state = .paused(left: left(at: now))
		case .paused(let left): state = .running(end: now + left)
		case .finished: state = .idle
		}
	}

	/// Catches up with the clock. True when the countdown ended just now.
	public mutating func settle(at now: Date) -> Bool {
		guard case .running(let end) = state else { return false }

		if end <= now {
			state = .finished
			return true
		}
		// The clock was set back. More than the whole length can't be left.
		if end > now + length { state = .running(end: now + length) }
		return false
	}

	public func left(at now: Date) -> TimeInterval {
		switch state {
		case .idle: length
		case .finished: 0
		case .running(let end): min(max(end.timeIntervalSince(now), 0), length)
		case .paused(let left): left
		}
	}

	/// Whole seconds, rounded up so that zero means over. The margin is for redraws a moment early.
	public func seconds(at now: Date) -> Int { Int((left(at: now) - 0.05).rounded(.up)) }

	/// "4:59", or "1:05 h" from one hour.
	public func text(at now: Date) -> String {
		let seconds = seconds(at: now)
		return seconds < 3600 ? String(format: "%d:%02d", seconds / 60, seconds % 60) : String(format: "%d:%02d h", seconds / 3600, seconds / 60 % 60)
	}
}
