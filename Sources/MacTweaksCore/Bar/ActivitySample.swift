/// The system's counters at one moment. They only grow, so use over time is the difference of two samples.
public struct ActivitySample {
	/// A core's time counters. They are 32-bit and wrap around.
	public struct Core {
		public var busy: UInt32
		public var idle: UInt32

		public init(busy: UInt32, idle: UInt32) {
			self.busy = busy
			self.idle = idle
		}
	}

	/// An interface's byte counters.
	public struct Traffic {
		public var received: UInt64
		public var sent: UInt64

		public init(received: UInt64, sent: UInt64) {
			self.received = received
			self.sent = sent
		}
	}

	/// A longer gap means the Mac slept.
	static let longestGap = Duration.seconds(10)

	public var time: ContinuousClock.Instant
	public var cores: [Core]
	/// By interface index.
	public var traffic: [Int: Traffic]

	public init(time: ContinuousClock.Instant, cores: [Core], traffic: [Int: Traffic]) {
		self.time = time
		self.cores = cores
		self.traffic = traffic
	}

	public func rates(since old: ActivitySample) -> ActivityRates {
		let elapsed = time - old.time
		guard elapsed > .zero, elapsed <= Self.longestGap else { return ActivityRates() }

		var rates = ActivityRates()
		if let (total, cores) = load(since: old) { (rates.cpu, rates.cores) = (total, cores) }
		if let (received, sent) = bytes(since: old) { (rates.down, rates.up) = (received / (elapsed / .seconds(1)), sent / (elapsed / .seconds(1))) }
		return rates
	}

	private func load(since old: ActivitySample) -> (total: Double, cores: [Double])? {
		guard cores.count == old.cores.count else { return nil }

		let spent = zip(cores, old.cores).map { (busy: $0.busy &- $1.busy, idle: $0.idle &- $1.idle) }
		// A counter that went back looks like a jump over most of its range.
		guard spent.allSatisfy({ max($0.busy, $0.idle) < UInt32.max / 2 }) else { return nil }

		let busy = spent.map { Double($0.busy) }
		let all = spent.map { Double($0.busy) + Double($0.idle) }
		let total = all.reduce(0, +)
		guard total > 0 else { return nil }

		return (busy.reduce(0, +) / total, zip(busy, all).map { $1 > 0 ? $0 / $1 : 0 })
	}

	/// Interfaces that just appeared count from the next sample on.
	private func bytes(since old: ActivitySample) -> (received: Double, sent: Double)? {
		let pairs = traffic.compactMap { index, new in old.traffic[index].map { (new: new, old: $0) } }
		guard !pairs.isEmpty || traffic.isEmpty, pairs.allSatisfy({ $0.new.received >= $0.old.received && $0.new.sent >= $0.old.sent }) else { return nil }

		return (pairs.reduce(0) { $0 + Double($1.new.received - $1.old.received) }, pairs.reduce(0) { $0 + Double($1.new.sent - $1.old.sent) })
	}
}

/// Loads are 0 to 1, traffic is in bytes per second. Nil when two samples can't tell.
public struct ActivityRates: Equatable {
	public var cpu: Double?
	public var cores: [Double] = []
	public var down: Double?
	public var up: Double?

	public init() {}
}
