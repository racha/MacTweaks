import AudioToolbox
import AVFoundation
import MacTweaksCore

/// Volume of the default output device.
enum Volume {
	/// Nil when the output has no volume of its own, as with some HDMI and USB devices.
	static func level() -> Double? {
		guard let device = defaultOutput(), isSettable(volumeAddress, on: device) else { return nil }

		return read(volumeAddress, from: device, initial: Float32(0)).map(Double.init)
	}

	static func set(_ level: Double) {
		guard let device = defaultOutput() else { return }

		write(Float32(level), to: volumeAddress, on: device)
		if level > 0, isMuted { isMuted = false }
	}

	static var isMuted: Bool {
		get { defaultOutput().flatMap { read(muteAddress, from: $0, initial: UInt32(0)) } == 1 }
		set { if let device = defaultOutput() { write(UInt32(newValue ? 1 : 0), to: muteAddress, on: device) } }
	}

	/// False when the output has no mute of its own.
	static var canMute: Bool { defaultOutput().map { isSettable(muteAddress, on: $0) } ?? false }

	private static let volumeAddress = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
	private static let muteAddress = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)

	private static let defaultOutputAddress = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
	private static let devicesAddress = address(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal)
	private static let system = AudioObjectID(kAudioObjectSystemObject)

	private static func defaultOutput() -> AudioObjectID? {
		let device = read(defaultOutputAddress, from: system, initial: AudioObjectID(kAudioObjectUnknown))
		return device == kAudioObjectUnknown ? nil : device
	}

	private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
		AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
	}

	private static func isSettable(_ address: AudioObjectPropertyAddress, on device: AudioObjectID) -> Bool {
		var address = address
		var settable: DarwinBoolean = false
		return AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
	}

	private static func read<Value: BitwiseCopyable>(_ address: AudioObjectPropertyAddress, from device: AudioObjectID, initial: Value) -> Value? {
		var (address, value) = (address, initial)
		var size = UInt32(MemoryLayout<Value>.size)
		return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? value : nil
	}

	private static func write<Value: BitwiseCopyable>(_ value: Value, to address: AudioObjectPropertyAddress, on device: AudioObjectID) {
		var (address, value) = (address, value)
		AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Value>.size), &value)
	}
}

// MARK: Output devices

struct OutputDevice: Identifiable, Equatable {
	let id: AudioObjectID
	let name: String
}

extension Volume {
	static var output: AudioObjectID? {
		get { defaultOutput() }
		set { if let newValue { write(newValue, to: defaultOutputAddress, on: system) } }
	}

	/// Every device sound can go to.
	static func outputs() -> [OutputDevice] {
		var address = devicesAddress
		var size = dataSize(of: address, on: system)
		var devices = [AudioObjectID](repeating: kAudioObjectUnknown, count: Int(size) / MemoryLayout<AudioObjectID>.stride)
		guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &devices) == noErr else { return [] }

		// The list can get shorter between the two calls.
		return devices.prefix(Int(size) / MemoryLayout<AudioObjectID>.stride)
			.filter { dataSize(of: Self.address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeOutput), on: $0) > 0 }
			.map { OutputDevice(id: $0, name: name(of: $0) ?? "Unknown output") }
	}

	private static func name(of device: AudioObjectID) -> String? {
		let name = read(address(kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal), from: device, initial: nil as Unmanaged<CFString>?)
		return name.flatMap { $0 }.map { $0.takeRetainedValue() as String }
	}

	private static func dataSize(of address: AudioObjectPropertyAddress, on object: AudioObjectID) -> UInt32 {
		var address = address
		var size: UInt32 = 0
		return AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr ? size : 0
	}

	/// Tells when the output, its level, its mute or the list of devices changes. Use it on one queue.
	final class Watcher {
		private static let changed = Notification.Name("app.mactweaks.volume-changed")
		// A C function, because Swift wraps a closure anew on each call and Core Audio then can't find the block to remove.
		// It runs on a Core Audio thread and may still arrive after the removal, so it touches no object.
		private static let listener: AudioObjectPropertyListenerProc = { _, _, _, _ in
			NotificationCenter.default.post(name: Watcher.changed, object: nil)
			return noErr
		}

		private var token: NSObjectProtocol?
		private var device: AudioObjectID?

		deinit { stop() }

		/// `onChange` runs on any thread. Call `follow` there with the new output.
		func start(onChange: @escaping () -> Void) {
			guard token == nil else { return }

			token = NotificationCenter.default.addObserver(forName: Self.changed, object: nil, queue: nil) { _ in onChange() }
			for address in [defaultOutputAddress, devicesAddress] { add(address, to: system) }
		}

		func follow(_ output: AudioObjectID?) {
			guard token != nil, output != device else { return }

			if let device { for address in [volumeAddress, muteAddress] { remove(address, from: device) } }
			device = output
			if let output { for address in [volumeAddress, muteAddress] { add(address, to: output) } }
		}

		func stop() {
			guard let token else { return }

			follow(nil)
			for address in [defaultOutputAddress, devicesAddress] { remove(address, from: system) }
			NotificationCenter.default.removeObserver(token)
			self.token = nil
		}

		private func add(_ address: AudioObjectPropertyAddress, to object: AudioObjectID) {
			var address = address
			AudioObjectAddPropertyListener(object, &address, Self.listener, id)
		}

		private func remove(_ address: AudioObjectPropertyAddress, from object: AudioObjectID) {
			var address = address
			AudioObjectRemovePropertyListener(object, &address, Self.listener, id)
		}

		/// Only tells two watchers apart, never read.
		private var id: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }
	}
}

/// Plays the sound macOS makes for its volume keys. Never blocks the caller.
final class VolumeSound {
	private static let file = URL(filePath: "/System/Library/LoginPlugins/BezelServices.loginPlugin/Contents/Resources/volume.aiff")
	// ponytail: a fixed wait for macOS to act on a posted key. If that turns out too short somewhere, listen for the volume change instead.
	private static let keyDelay = 0.15

	private let queue = DispatchQueue(label: "app.mactweaks.volume-sound", qos: .userInitiated)
	private var player: AVAudioPlayer? // on the queue; the sound stops when it goes away

	func play(after change: VolumeChange) {
		queue.asyncAfter(deadline: .now() + (change == .keys ? Self.keyDelay : 0)) { [self] in
			let macPlaysSound = UserDefaults.standard.integer(forKey: "com.apple.sound.beep.feedback") == 1
			guard change.needsSound(level: Volume.level(), isMuted: Volume.isMuted, macPlaysSound: macPlaysSound) else { return }

			// A new player each time, so it uses the current output.
			player = try? AVAudioPlayer(contentsOf: Self.file)
			player?.play()
		}
	}
}
