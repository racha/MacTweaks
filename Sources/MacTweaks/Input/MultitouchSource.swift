import AppKit
import CMultitouch
import MacTweaksCore

/// Touch frames from every trackpad, delivered on the main thread. One instance at a time: the C callback has no context pointer.
final class MultitouchSource {
	private struct Device {
		let handle: CMTDevice
		let id: Int
		let aspect: Double
		// Trackpad timestamps have their own epoch. The smallest gap seen is the clock difference plus the least delay.
		var clockOffset = Double.infinity
	}

	private static let touchingStates: ClosedRange<Int32> = 3...4
	private static let fallbackAspect = 1.6
	private static let pollInterval = 5.0

	private static weak var current: MultitouchSource?

	var onFrame: ((TouchFrame) -> Void)?
	var onDevicesChanged: ((Int) -> Void)?

	private var devices: [Int: Device] = [:]
	private var listedIDs: Set<Int> = []
	private var touching: Set<Int> = []
	private var pollTimer: Timer?
	private var wakeObserver: NSObjectProtocol?

	private static let frameCallback: CMTFrameCallback = { device, touches, count, timestamp, _ in
		let points = UnsafeBufferPointer(start: touches, count: Int(count)).filter { touchingStates.contains($0.state) }.map { touch in
			TouchPoint(id: Int(touch.identifier), x: Double(touch.x), y: Double(touch.y))
		}
		let id = Int(bitPattern: UInt(CMTDeviceGetID(device)))
		let uptime = ProcessInfo.processInfo.systemUptime
		DispatchQueue.main.async { current?.received(points, from: id, timestamp: timestamp, uptime: uptime) }
		return 0
	}

	deinit { stop() }

	func start() {
		guard pollTimer == nil, CMTAvailable() else { return }

		Self.current = self
		startDevices(Self.trackpads())
		wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
			self?.rebuild(Self.trackpads())
		}
		// ponytail: polling misses a trackpad that drops out and returns within one interval; upgrade = IOKit matching notifications.
		let timer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in self?.poll() }
		timer.tolerance = 1
		RunLoop.main.add(timer, forMode: .common)
		pollTimer = timer
	}

	func stop() {
		pollTimer?.invalidate()
		pollTimer = nil
		wakeObserver.map(NSWorkspace.shared.notificationCenter.removeObserver)
		wakeObserver = nil
		stopDevices()
		liftAll()
	}

	private func poll() {
		let found = Self.trackpads()
		if Set(found.map(\.id)) != listedIDs { rebuild(found) }
	}

	private func rebuild(_ found: [Device]) {
		stopDevices()
		// Frames from the old handles may still be queued on main. The lift has to come after them.
		DispatchQueue.main.async { [weak self] in
			guard let self, pollTimer != nil else { return }

			liftAll()
			stopDevices()
			startDevices(found)
		}
	}

	private func startDevices(_ found: [Device]) {
		listedIDs = Set(found.map(\.id))
		for device in found {
			CMTRegisterFrameCallback(device.handle, Self.frameCallback)
			if CMTDeviceStart(device.handle) { devices[device.id] = device } else { CMTUnregisterFrameCallback(device.handle, Self.frameCallback) }
		}
		onDevicesChanged?(devices.count)
	}

	private func stopDevices() {
		for device in devices.values {
			CMTUnregisterFrameCallback(device.handle, Self.frameCallback)
			CMTDeviceStop(device.handle)
		}
		devices = [:]
	}

	private func liftAll() {
		let time = ProcessInfo.processInfo.systemUptime
		for id in touching { onFrame?(TouchFrame(deviceID: id, time: time)) }
		touching = []
	}

	private func received(_ points: [TouchPoint], from id: Int, timestamp: Double, uptime: Double) {
		guard var device = devices[id] else { return }

		device.clockOffset = min(device.clockOffset, uptime - timestamp)
		devices[id] = device
		if points.isEmpty { touching.remove(id) } else { touching.insert(id) }
		onFrame?(TouchFrame(deviceID: id, time: timestamp + device.clockOffset, aspect: device.aspect, touches: points))
	}

	private static func trackpads() -> [Device] {
		let handles = CMTCopyDevices() as? [CMTDevice] ?? []
		return handles.compactMap { handle in
			var (width, height): (Int32, Int32) = (0, 0)
			let hasSize = CMTDeviceGetSurfaceSize(handle, &width, &height)
			let aspect = hasSize ? Double(width) / Double(height) : fallbackAspect
			// A Magic Mouse is in the same list; its touch surface is taller than it is wide.
			guard aspect > 1 else { return nil }

			return Device(handle: handle, id: Int(bitPattern: UInt(CMTDeviceGetID(handle))), aspect: aspect)
		}
	}
}
