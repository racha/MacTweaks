import AppKit
import ApplicationServices
import CoreVideo
import MacTweaksCore
import os

/// Reads where the Dock shows our tiles while it is on screen, and whether it stands still there. All state lives on `queue`; timer and display link only ask for the next look.
final class DockFollower {
	/// `far` is while the Dock is hidden and the pointer nowhere near it. That is most of the day, so it has to cost next to nothing.
	private static let checkInterval = (far: 0.25, near: 1.0 / 30, shown: 0.1)
	/// From the bottom edge. The Dock may open in the next frame at the edge itself, and soon when the pointer is near it.
	private static let distance = (edge: 6.0, near: 120.0)
	/// How long the Dock may still react after the pointer left it, or after its last change.
	private static let calmDelay = 1.0
	private static let magnifyTime = 0.3
	/// A calm Dock is read on every second check, 5 times a second. A little less than that time, because timers are never exact.
	private static let calmInterval = 0.18
	/// Costs as much as reading all tiles, and those show first that the Dock hides.
	private static let windowInterval = 0.1
	/// The full window list costs 60 times more than the Dock's own window, which exists while it is hidden too. So the list is only needed after a restart, and in case the Dock got another window.
	private static let searchInterval = (restarted: 0.2, normal: 2.0)
	/// A new Dock needs a moment to make its window.
	private static let restartTime = 5.0
	private static let pidInterval = 0.5
	private static let itemCheckInterval = 0.5
	private static let linkTimeout = 0.5
	private static let messagingTimeout: Float = 0.25
	private static let defaultFrameTime = 1.0 / 60

	/// On the main thread, only when something changed. The frames are the ones where the Dock stands still, also while it slides. Nil while our tiles are out of sight.
	var onChange: (DockReveal.Phase, DockGeometry?) -> Void = { _, _ in }
	/// On the main thread: whether the Dock was without our tiles for a while, until they are found.
	var onMissing: (Bool) -> Void = { _ in }

	private let queue = DispatchQueue(label: "app.mactweaks.dock-follower", qos: .userInteractive, autoreleaseFrequency: .workItem)
	private let isReading = OSAllocatedUnfairLock(initialState: false)
	private var timer: DispatchSourceTimer?
	private var timerInterval = 0.0
	private var link: CVDisplayLink?
	private var lastSearch = 0.0
	private var pidFound = 0.0

	private var ours: [Int] = []
	private var othersCount = 0

	private var pid: pid_t = 0
	private var windowID: CGWindowID = 0
	private var windowBounds = CGRect.null
	private var display = CGRect.null
	private var isShown = false
	private var list: AXUIElement?
	private var itemCount = 0
	/// `itemCount` is forgotten each time the Dock opens, this is not.
	private var basis = DockRestSize.Basis(iconSize: nil, itemCount: 0, display: .null)
	private var magnifiedSize: CGFloat?
	private var tiles: [AXUIElement] = []
	private var lastItemCheck = 0.0
	private var missing = MissingTiles() {
		didSet {
			let areMissing = missing.areMissing
			if areMissing != oldValue.areMissing { DispatchQueue.main.async { [self] in onMissing(areMissing) } }
		}
	}

	private var reveal = DockReveal()
	private var restWidth = DockRestSize()
	private var last: DockGeometry?
	private var lastRead = 0.0
	private var lastWindowRead = 0.0
	private var lastChange = 0.0
	private var sent: (phase: DockReveal.Phase, geometry: DockGeometry?) = (.hidden, nil)

	private var pointer = CGPoint.zero
	private var pointerMoved = 0.0
	/// The last time the pointer was seen on the Dock.
	private var pointerInDock = 0.0

	private var now: Double { ProcessInfo.processInfo.systemUptime }

	/// `ours` are places in the Dock's list, the separator's last. Empty stops following.
	func follow(_ ours: [Int], othersCount: Int) {
		queue.async { [self] in
			guard ours != self.ours || othersCount != self.othersCount else { return }

			(self.ours, self.othersCount) = (ours, othersCount)
			forgetItems()
			if ours.isEmpty { stop() } else { setTimer(Self.checkInterval.far) }
		}
	}

	func editStarted() { queue.async { [self] in missing = MissingTiles() } }

	private func stop() {
		hide()
		timer?.cancel()
		timer = nil
		(timerInterval, pid, windowID, reveal, restWidth) = (0, 0, 0, DockReveal(), DockRestSize())
	}

	private func setTimer(_ interval: Double) {
		guard interval != timerInterval else { return }

		timerInterval = interval
		let timer = timer ?? DispatchSource.makeTimerSource(queue: queue)
		timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(interval < Self.checkInterval.shown ? 1 : Int(interval * 100)))
		guard self.timer == nil else { return }

		timer.setEventHandler { [weak self] in self?.check() }
		timer.resume()
		self.timer = timer
	}

	// MARK: Checking

	private func check() {
		if pid == 0 || kill(pid, 0) != 0 {
			hide()
			forgetItems()
			(pid, windowID) = (0, 0)
			// Looking through all processes on every check would cost too much while there is no Dock.
			guard now - lastSearch > Self.pidInterval else { return }

			pid = DockSpace.dockPid() ?? 0
			(lastSearch, pidFound) = (pid == 0 ? now : 0, now)
			(reveal, restWidth) = (DockReveal(), DockRestSize())
		}
		guard pid != 0 else { return }

		followPointer()
		let near = pointerDisplay()
		guard isShown else {
			if let window = dockWindow(mayBeNew: near != nil) { return show(window) }
			guard let near else { return setTimer(Self.checkInterval.far) }
			return setTimer(near.distance < Self.distance.edge ? Self.frameTime(of: near.id) : Self.checkInterval.near)
		}

		if near != nil || isLively {
			// A display that went away or to sleep takes its link with it.
			if link == nil || now - lastRead > Self.linkTimeout { startLink() }
		} else {
			stopLink()
			if now - lastRead > Self.calmInterval { read() }
		}
	}

	private func followPointer() {
		guard let location = CGEvent(source: nil)?.location else { return }

		if location != pointer { (pointer, pointerMoved) = (location, now) }
		if isPointerInDock { pointerInDock = now }
	}

	private var isPointerInDock: Bool {
		guard isShown, let last, let top = last.tileFrames.map(\.minY).min() else { return false }
		return (last.display.minX..<last.display.maxX).contains(pointer.x) && (top...last.display.maxY).contains(pointer.y)
	}

	/// The Dock slides, or may start to in the next frame, or its icons grow under the pointer. Anything else can wait for the next calm read.
	private var isLively: Bool {
		if reveal.phase == .waiting { return now - lastChange < Self.calmDelay }
		return isPointerInDock ? magnifiedSize != nil && now - pointerMoved < Self.magnifyTime : now - pointerInDock < Self.calmDelay
	}

	/// The display whose bottom edge the pointer is close to.
	private func pointerDisplay() -> (id: CGDirectDisplayID, distance: Double)? {
		var id = CGDirectDisplayID(), count: UInt32 = 0
		guard CGGetDisplaysWithPoint(pointer, 1, &id, &count) == .success, count > 0 else { return nil }
		let distance = CGDisplayBounds(id).maxY - pointer.y
		return distance < Self.distance.near ? (id, distance) : nil
	}

	private static func frameTime(of display: CGDirectDisplayID) -> Double {
		// Zero for displays that don't say.
		guard let rate = CGDisplayCopyDisplayMode(display)?.refreshRate, rate > 0 else { return defaultFrameTime }
		return 1 / rate
	}

	// MARK: The Dock's window

	/// Nil while the Dock isn't on screen. `mayBeNew` also looks for another window than the known one, now and then.
	private func dockWindow(mayBeNew: Bool = false) -> [CFString: Any]? {
		var ids: [UnsafeRawPointer?] = [UnsafeRawPointer(bitPattern: UInt(windowID))]
		let known = windowID == 0 ? nil : CFArrayCreate(nil, &ids, 1, nil).flatMap { CGWindowListCreateDescriptionFromArray($0) as? [[CFString: Any]] }?.first
		if let known, Self.isOnScreen(known) { return known }

		let isRestarting = known == nil && now - pidFound < Self.restartTime
		guard known == nil || mayBeNew, now - lastSearch > (isRestarting ? Self.searchInterval.restarted : Self.searchInterval.normal) else { return nil }

		lastSearch = now
		let windows = (CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[CFString: Any]] ?? [])
			.filter { $0[kCGWindowOwnerPID] as? pid_t == pid && $0[kCGWindowLayer] as? Int == Int(CGWindowLevelForKey(.dockWindow)) }
		let shown = windows.first(where: Self.isOnScreen)
		windowID = (shown ?? known ?? windows.first)?[kCGWindowNumber] as? CGWindowID ?? 0
		return shown
	}

	private static func isOnScreen(_ window: [CFString: Any]) -> Bool { window[kCGWindowIsOnscreen] as? Bool == true }

	private func use(_ window: [CFString: Any]) {
		windowID = window[kCGWindowNumber] as? CGWindowID ?? 0
		lastWindowRead = now
		let bounds = (window[kCGWindowBounds] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } ?? .null
		guard bounds != windowBounds else { return }

		windowBounds = bounds
		var id = CGDirectDisplayID(), count: UInt32 = 0
		CGGetDisplaysWithPoint(CGPoint(x: bounds.midX, y: bounds.midY), 1, &id, &count)
		display = count > 0 ? CGDisplayBounds(id) : bounds
		if let link, count > 0 { CVDisplayLinkSetCurrentCGDisplay(link, id) }
	}

	private func show(_ window: [CFString: Any]) {
		isShown = true
		windowBounds = .null
		use(window)
		setTimer(Self.checkInterval.shown)
		(last, lastChange) = (nil, now)
		readSettings()
		// Starts at once with the tiles known from last time, and looks at all items right after.
		if tiles.isEmpty { findItems() } else { (lastItemCheck, itemCount) = (now, -1) }
		startLink()
		read()
	}

	private func hide() {
		guard isShown else { return }

		stopLink()
		(isShown, last) = (false, nil)
		missing.interrupt()
		disappear()
	}

	// MARK: Reading

	private func startLink() {
		stopLink()
		lastRead = now
		CVDisplayLinkCreateWithActiveCGDisplays(&link)
		guard let link else { return }

		var id = CGDirectDisplayID(), count: UInt32 = 0
		CGGetDisplaysWithPoint(CGPoint(x: display.midX, y: display.midY), 1, &id, &count)
		if count > 0 { CVDisplayLinkSetCurrentCGDisplay(link, id) }
		CVDisplayLinkSetOutputHandler(link) { [weak self] _, _, _, _, _ in
			self?.requestFrame()
			return kCVReturnSuccess
		}
		CVDisplayLinkStart(link)
	}

	private func stopLink() {
		link.map { _ = CVDisplayLinkStop($0) }
		link = nil
	}

	/// Skips a frame while the last one isn't done, so a slow Dock never builds up a queue.
	private func requestFrame() {
		let isFree = isReading.withLock { isBusy in
			defer { isBusy = true }
			return !isBusy
		}
		guard isFree else { return }

		queue.async { [self] in
			if link != nil { frame() }
			isReading.withLock { $0 = false }
		}
	}

	private func frame() {
		followPointer()
		if isLively || now - lastRead > Self.calmInterval { read() }
	}

	private func read() {
		guard isShown else { return }

		lastRead = now
		if now - lastWindowRead > Self.windowInterval {
			guard let window = dockWindow() else { return hide() }
			use(window)
		}
		if now - lastItemCheck > Self.itemCheckInterval { checkItems() }
		guard var geometry = readGeometry() else {
			(tiles, last) = ([], nil)
			return disappear()
		}

		let isStill = last?.tileFrames == geometry.tileFrames && last?.separator == geometry.separator
		if !isStill { lastChange = now }
		basis.display = display
		geometry.restWidth = restWidth.update(geometry.tileFrames, isStill: isStill, basis: basis)
		last = geometry
		let bottom = geometry.separator.maxY
		reveal.update(bottom: bottom, displayBottom: display.maxY, time: now)
		send(reveal.phase, geometry.moved(by: reveal.rest(onDisplayEndingAt: display.maxY).map { $0 - bottom } ?? 0))
	}

	private func disappear() {
		reveal.hide()
		send(.hidden, nil)
	}

	private func send(_ phase: DockReveal.Phase, _ geometry: DockGeometry?) {
		guard (phase, geometry) != sent else { return }

		sent = (phase, geometry)
		DispatchQueue.main.async { [self] in onChange(phase, geometry) }
	}

	private func readGeometry() -> DockGeometry? {
		let frames = tiles.compactMap(frame)
		guard frames.count == tiles.count, let separator = frames.last else { return nil }
		// At a side of the screen the tiles are on top of each other. DockSpace says so on the Bar page.
		guard zip(frames, frames.dropFirst()).allSatisfy({ $0.minX < $1.minX }) else { return nil }

		return DockGeometry(tileFrames: frames.dropLast(), separator: separator, display: display, restWidth: 0, magnifiedSize: magnifiedSize)
	}

	// MARK: The Dock's items

	private func forgetItems() {
		(list, tiles) = (nil, [])
		lastItemCheck = 0
		missing = MissingTiles()
	}

	private func checkItems() {
		readSettings()
		var count: CFIndex = 0
		let isKnown = list.map { AXUIElementGetAttributeValueCount($0, kAXChildrenAttribute as CFString, &count) == .success } ?? false
		if isKnown, count == itemCount, !tiles.isEmpty { lastItemCheck = now } else { findItems() }
	}

	private func readSettings() {
		let domain = "com.apple.dock" as CFString
		CFPreferencesAppSynchronize(domain)
		func value(_ key: String) -> NSNumber? { CFPreferencesCopyAppValue(key as CFString, domain) as? NSNumber }
		basis.iconSize = value("tilesize")?.doubleValue
		magnifiedSize = value("magnification")?.boolValue == true ? CGFloat(value("largesize")?.doubleValue ?? 0) : nil
	}

	private func findItems() {
		lastItemCheck = now
		tiles = []
		let app = limited(AXUIElementCreateApplication(pid))
		let children = value(app, kAXChildrenAttribute) as? [AXUIElement] ?? []
		list = children.first { value(limited($0), kAXRoleAttribute) as? String == kAXListRole && value($0, kAXSubroleAttribute) as? String != "AXProcessSwitcherList" }
		let elements = list.flatMap { value($0, kAXChildrenAttribute) } as? [AXUIElement] ?? []
		itemCount = elements.count
		basis.itemCount = itemCount

		let items = elements.map { DockItem(subrole: value(limited($0), kAXSubroleAttribute) as? String ?? "", title: value($0, kAXTitleAttribute) as? String ?? "") }
		tiles = DockItems.pick(ours, othersCount: othersCount, from: items).map { elements[$0] }
		missing.update(itemCount: itemCount, areFound: !tiles.isEmpty, time: now)
	}

	/// Without a limit, a Dock that hangs holds up every read for 6 seconds.
	private func limited(_ element: AXUIElement) -> AXUIElement {
		AXUIElementSetMessagingTimeout(element, Self.messagingTimeout)
		return element
	}

	private func value(_ element: AXUIElement, _ name: String) -> AnyObject? {
		var value: AnyObject?
		return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
	}

	private func frame(_ element: AXUIElement) -> CGRect? {
		var values: CFArray?
		let names = [kAXPositionAttribute, kAXSizeAttribute] as CFArray
		guard AXUIElementCopyMultipleAttributeValues(element, names, AXCopyMultipleAttributeOptions(), &values) == .success else { return nil }
		guard let pair = values as? [AnyObject], pair.count == 2, pair.allSatisfy({ CFGetTypeID($0) == AXValueGetTypeID() }) else { return nil }

		var (origin, size) = (CGPoint.zero, CGSize.zero)
		guard AXValueGetValue(pair[0] as! AXValue, .cgPoint, &origin), AXValueGetValue(pair[1] as! AXValue, .cgSize, &size) else { return nil }
		return CGRect(origin: origin, size: size)
	}
}
