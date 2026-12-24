import Foundation

/// Calls back at a date, also when it passed during sleep, and whenever the clock is changed. The caller checks what is due.
@MainActor
public final class EndTimer {
	private let check: @MainActor () -> Void
	private var timer: DispatchSourceTimer?
	private var clockObserver: NSObjectProtocol?

	public init(check: @escaping @MainActor () -> Void) { self.check = check }

	/// Replaces the date. Nil stops everything.
	public func set(_ end: Date?) {
		timer?.cancel()
		timer = nil
		if let clockObserver { NotificationCenter.default.removeObserver(clockObserver) }
		clockObserver = nil
		guard let end else { return }

		let timer = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
		timer.schedule(wallDeadline: .now() + max(end.timeIntervalSinceNow, 0), leeway: .milliseconds(10))
		timer.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.check() } }
		timer.activate()
		self.timer = timer
		clockObserver = NotificationCenter.default.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { [weak self] _ in
			MainActor.assumeIsolated { self?.check() }
		}
	}
}
