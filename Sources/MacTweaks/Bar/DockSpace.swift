import AppKit
import MacTweaksCore
import os

/// What the Dock's settings say about our tiles.
struct DockSpaceStatus: Equatable {
	enum Problem { case sideDock, tilesChanged, marksLost, unreadable, noBackup, notWritten, changedMeanwhile, dockGone, tooManyRestarts, notShown }

	var found = DockLayout.Found()
	var othersCount = 0
	var problem: Problem?
	var isEditing = false
	/// The backup is made right before the first edit ever.
	var hasBackup = false

	var hasTiles: Bool { !found.indexes.isEmpty }

	/// `areMissing` is what the Dock on screen says. It only counts when the settings are right and stay as they are.
	func seen(areMissing: Bool) -> DockSpaceStatus {
		guard areMissing, problem == nil, !isEditing else { return self }

		var status = self
		status.problem = .notShown
		return status
	}
}

/// Keeps the wanted number of blank tiles in the Dock. Everything below `queue` runs there, so there is never more than one edit.
final class DockSpace: @unchecked Sendable {
	private static let domain = "com.apple.dock" as CFString
	private static let othersKey = "persistent-others"
	private static let program = "/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock"
	/// Every edit is asked for by a click. This only takes two quick ones together.
	private static let editDelay = 0.3
	private static let checkInterval = 3.0
	private static let restartLimit = 3
	private static let restartWindow = 60.0
	private static let restartTimeout = 5.0
	/// The Dock needs this long after a restart to load, and to save its settings if it wants to.
	private static let settleTime = 1.5
	private static let sessionEndPause = 60.0

	let backupURL: URL
	/// On the main thread, after every change.
	var onStatus: (DockSpaceStatus) -> Void = { _ in }

	private let queue = DispatchQueue(label: "app.mactweaks.dock-space", qos: .userInitiated)
	private let sessionEnd = OSAllocatedUnfairLock(initialState: -Double.infinity)
	private let defaults = UserDefaults.standard

	private var timer: DispatchSourceTimer?
	private var status = DockSpaceStatus()
	private var published: DockSpaceStatus?
	private var wanted: Int?
	private var isTrusted = false
	private var needsEdit = false
	private var isFirstLook = true
	private var due = 0.0
	private var failure: DockSpaceStatus.Problem?
	/// As `look` read it, so one step never sees two different lists.
	private var others: [DockLayout.Tile]?

	init(folder: URL) { backupURL = folder.appending(path: "Dock-before-Bar.plist") }

	/// Zero takes our tiles out. Adding needs Accessibility, because without it nothing could be drawn on them.
	func want(_ count: Int, isTrusted: Bool) {
		queue.async { [self] in
			self.isTrusted = isTrusted
			if count != wanted {
				wanted = count
				requestEdit(after: Self.editDelay)
			}
			step()
		}
	}

	/// Edits even when the person changed our tiles, or after a failure. `evenIfRight` is for a Dock that doesn't show what its settings say: only a restart makes it read them again.
	func retry(evenIfRight: Bool) {
		queue.async { [self] in
			isFirstLook = false
			requestEdit(after: 0)
			step(evenIfRight: evenIfRight)
		}
	}

	func check() { queue.async { [self] in step() } }

	/// Calls back on the main thread once our tiles are gone, or can't be taken out.
	func remove(then done: @escaping @MainActor () -> Void) {
		queue.async { [self] in
			wanted = 0
			isFirstLook = false
			requestEdit(after: 0)
			step()
			DispatchQueue.main.async(execute: done)
		}
	}

	/// For blank tiles that can't be told apart: takes out every one right of the divider, the person's own too. Only ever on the person's own click.
	func removeBlankSpaces() {
		queue.async { [self] in
			wanted = 0
			isFirstLook = false
			needsEdit = false
			status.isEditing = true
			publish()
			failure = clear()
			step()
		}
	}

	/// The Dock is never restarted while macOS logs out or shuts down. Ends by itself, because the person can still cancel that.
	func sessionIsEnding() { sessionEnd.withLock { $0 = Self.now } }

	// MARK: On the queue

	private static var now: Double { ProcessInfo.processInfo.systemUptime }
	private var isSessionEnding: Bool { Self.now - sessionEnd.withLock { $0 } < Self.sessionEndPause }

	private func requestEdit(after delay: Double) {
		needsEdit = true
		failure = nil
		due = Self.now + delay
		if delay > 0 { queue.asyncAfter(deadline: .now() + delay) { [self] in step() } }
	}

	private func step(evenIfRight: Bool = false) {
		guard let wanted else { return }

		look()
		// The person waited as asked, so the banner with the button to remove them is back without another click.
		if failure == .tooManyRestarts, hasLostMarks, recentRestarts.count < Self.restartLimit { failure = nil }
		// Taken out or changed since the last run: that was the person, so ask before putting them back.
		if isFirstLook, wanted > 0, let record, status.found.indexes.count < record.tiles || !status.found.isIntact { needsEdit = false }
		isFirstLook = false

		if isRight, !evenIfRight { (needsEdit, failure) = (false, nil) }
		if needsEdit, Self.now >= due, canEdit {
			status.isEditing = true
			publish()
			failure = edit(to: wanted)
			needsEdit = false
			look()
			if isRight { failure = nil }
		}
		status.isEditing = needsEdit && canEdit
		status.problem = problem
		status.hasBackup = FileManager.default.fileExists(atPath: backupURL.path)
		publish()
		schedule(isOn: wanted > 0 || needsEdit || status.problem != nil)
	}

	/// The Dock's list as it is saved now. Some Docks drop every mark when they save it, so ours are also told by what the last edit left.
	private func read() -> [DockLayout.Tile]? {
		let list = saved()
		guard let list, let record else { return list }

		let marked = DockLayout.marked(list, tiles: record.tiles, ownSpacers: record.ownSpacers, ownAtFirst: ownAtFirst)
		if DockLayout.strips(raw: list, list: marked) { rememberStripping() }
		return marked
	}

	/// The list with only the marks that are really in it.
	private func saved() -> [DockLayout.Tile]? {
		_ = Self.synchronize()
		return Self.value(Self.othersKey) as? [DockLayout.Tile]
	}

	/// The blank tiles in the backup, which is from before Bar changed anything. Nil without a readable one.
	private lazy var ownAtFirst = (readBackup()?[Self.othersKey] as? [DockLayout.Tile]).map(DockLayout.unmarkedSpacers)

	private var isAtBottom: Bool { ["bottom", nil].contains(Self.value("orientation") as? String) }

	private var isRight: Bool {
		// Someone who never used Bar has no use for a warning about the Dock's settings.
		if others == nil { return wanted == 0 && (record?.tiles ?? 0) == 0 }
		return status.found.widgetTiles == wanted && status.found.isIntact && !hasLostMarks
	}

	private var canEdit: Bool { others != nil && !hasLostMarks && !isSessionEnding && (wanted == 0 || isTrusted && isAtBottom) }

	private var problem: DockSpaceStatus.Problem? {
		if others == nil { return isRight ? nil : .unreadable }
		if let failure { return failure }
		if hasLostMarks { return .marksLost }
		guard wanted != 0 else { return nil }

		if !isAtBottom { return .sideDock }
		return needsEdit || isRight ? nil : .tilesChanged
	}

	/// Fewer of our tiles than we left there, but more blank ones than the person had: those may be ours, so nothing is touched.
	private var hasLostMarks: Bool {
		guard let record, let others else { return false }
		return DockLayout.hasLostMarks(in: others, tiles: record.tiles, ownSpacers: record.ownSpacers, strips: record.strips)
	}

	private func look() {
		others = read()
		status.found = DockLayout.find(in: others ?? [])
		status.othersCount = others?.count ?? 0
	}

	private func publish() {
		guard status != published else { return }

		published = status
		DispatchQueue.main.async { [self, status] in onStatus(status) }
	}

	/// Notices when the person drags our tiles, moves the Dock to a side, or fixes a problem.
	private func schedule(isOn: Bool) {
		guard isOn != (timer != nil) else { return }

		timer?.cancel()
		timer = nil
		guard isOn else { return }

		let timer = DispatchSource.makeTimerSource(queue: queue)
		timer.schedule(deadline: .now() + Self.checkInterval, repeating: Self.checkInterval, leeway: .seconds(1))
		timer.setEventHandler { [weak self] in self?.step() }
		timer.resume()
		self.timer = timer
	}

	// MARK: Editing

	private func edit(to count: Int) -> DockSpaceStatus.Problem? {
		// Taking our tiles out only undoes what we did, so it doesn't wait for a backup that can't be read or made.
		guard saveBackup() || count == 0 else { return .noBackup }

		var problem = DockSpaceStatus.Problem.changedMeanwhile
		for _ in 1...2 {
			guard recentRestarts.count < Self.restartLimit else { return .tooManyRestarts }

			guard let before = read() else { return .unreadable }

			let next = DockLayout.reserve(count, in: before)
			let (oldRecord, ownSpacers) = (record, DockLayout.unmarkedSpacers(in: before))
			record = Record(tiles: next.count - DockLayout.reserve(0, in: before).count, ownSpacers: ownSpacers, strips: oldRecord?.strips ?? false)
			let isSaved = Self.write(next)
			let list = isSaved ? saved() : nil
			guard let list, list as NSArray == next as NSArray else {
				// An unsaved list would be saved with the next one. Another program's list stays.
				if !isSaved { _ = Self.write(before) }
				// More blank tiles than before, and not ours by their marks: with the old record another try would add a set beside them.
				if let list, DockLayout.outcome(of: list, wanted: count, ownSpacers: ownSpacers) == .lostMarks {
					rememberStripping()
					return .marksLost
				}
				record = oldRecord
				problem = isSaved ? .changedMeanwhile : .notWritten
				continue
			}
			guard !isSessionEnding else { return nil }
			guard restartDock() else { return .dockGone }

			look()
			let outcome = DockLayout.outcome(of: others ?? [], wanted: count, ownSpacers: ownSpacers)
			if DockLayout.strips(raw: others ?? [], list: others ?? [], afterEdit: outcome) { rememberStripping() }
			switch outcome {
			case .done: return nil
			// The record stays, so these tiles are never taken for the person's own and nothing is added to them.
			case .lostMarks: return .marksLost
			case .changed: problem = .changedMeanwhile
			}
		}
		return problem
	}

	/// Goes on without a backup, because this is the way out when nothing else works.
	private func clear() -> DockSpaceStatus.Problem? {
		guard !isSessionEnding else { return nil }
		guard recentRestarts.count < Self.restartLimit else { return .tooManyRestarts }
		guard let before = read() else { return .unreadable }

		_ = saveBackup()
		let (next, cleared) = (DockLayout.withoutSpacers(before), Record(tiles: 0, ownSpacers: 0, strips: record?.strips ?? false))
		guard next.count < before.count else {
			record = cleared
			return nil
		}
		guard Self.write(next) else {
			_ = Self.write(before)
			return .notWritten
		}
		guard restartDock() else { return .dockGone }

		// The record stays until the Dock is seen without them. One that saved its old list over ours still shows them, and the banner with its button has to come back.
		if let list = saved(), DockLayout.isCleared(list) { record = cleared }
		return nil
	}

	private static func value(_ key: String) -> CFPropertyList? { CFPreferencesCopyValue(key as CFString, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) }

	private static func synchronize() -> Bool { CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) }

	private static func write(_ others: [DockLayout.Tile]) -> Bool {
		CFPreferencesSetValue(othersKey as CFString, others as CFArray, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
		return synchronize()
	}

	/// Once, before the first edit ever. False means that nothing may be edited.
	private func saveBackup() -> Bool {
		if FileManager.default.fileExists(atPath: backupURL.path) { return readBackup() != nil }

		_ = Self.synchronize()
		guard
			let settings = CFPreferencesCopyMultiple(nil, Self.domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String: Any],
			settings["persistent-apps"] != nil, settings[Self.othersKey] != nil
		else { return false }

		do {
			try FileManager.default.createDirectory(at: backupURL.deletingLastPathComponent(), withIntermediateDirectories: true)
			try PropertyListSerialization.data(fromPropertyList: settings, format: .binary, options: 0).write(to: backupURL, options: .atomic)
		} catch {
			return false
		}
		guard readBackup() == settings as NSDictionary else { return false }

		ownAtFirst = DockLayout.unmarkedSpacers(in: settings[Self.othersKey] as? [DockLayout.Tile] ?? [])
		return true
	}

	private func readBackup() -> NSDictionary? {
		(try? Data(contentsOf: backupURL)).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? NSDictionary
	}

	// MARK: Remembered between launches

	/// What the last edit left in the Dock, and what is known about this Dock.
	private struct Record {
		var tiles: Int
		var ownSpacers: Int
		/// This Dock was seen to drop our marks. Counts alone can't tell that from the person taking tiles out, so it is kept for good.
		var strips: Bool
	}

	private var record: Record? {
		get {
			guard let saved = defaults.dictionary(forKey: "barDockTiles") as? [String: Int], let tiles = saved["tiles"] else { return nil }
			return Record(tiles: tiles, ownSpacers: saved["ownSpacers"] ?? 0, strips: saved["strips"] == 1)
		}
		set { defaults.set(newValue.map { ["tiles": $0.tiles, "ownSpacers": $0.ownSpacers, "strips": $0.strips ? 1 : 0] }, forKey: "barDockTiles") }
	}

	private func rememberStripping() { if record?.strips == false { record?.strips = true } }

	private var recentRestarts: [Double] {
		(defaults.array(forKey: "barDockRestarts") as? [Double] ?? []).filter { (0..<Self.restartWindow).contains(Date.now.timeIntervalSince1970 - $0) }
	}

	// MARK: The Dock itself

	private func restartDock() -> Bool {
		defaults.set(recentRestarts + [Date.now.timeIntervalSince1970], forKey: "barDockRestarts")
		let old = Self.dockPid()
		if let old, kill(old, SIGTERM) != 0 { return false }

		let deadline = Self.now + Self.restartTimeout
		while Self.now < deadline {
			Thread.sleep(forTimeInterval: 0.05)
			guard let new = Self.dockPid(), new != old else { continue }

			Thread.sleep(forTimeInterval: Self.settleTime)
			return true
		}
		return false
	}

	/// From the process list, because `NSRunningApplication` is only up to date while the main run loop runs.
	static func dockPid() -> pid_t? {
		var pids = [pid_t](repeating: 0, count: 8192)
		let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
		guard count > 0 else { return nil }

		var path = [CChar](repeating: 0, count: 4096)
		return pids.prefix(Int(count)).first { pid in
			guard proc_pidpath(pid, &path, UInt32(path.count)) > 0, String(cString: path) == program else { return false }

			// With fast user switching every signed-in user has a Dock.
			var info = proc_bsdinfo()
			let size = Int32(MemoryLayout<proc_bsdinfo>.size)
			return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size && info.pbi_uid == getuid() && info.pbi_status != UInt32(SZOMB)
		}
	}
}
