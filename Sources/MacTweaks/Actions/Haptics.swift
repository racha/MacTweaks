import AppKit
import CMultitouch
import MacTweaksCore

/// Plays haptics on the trackpad's own motor, which has strengths that `NSHapticFeedbackManager` lacks. Never blocks the caller.
final class Haptics {
	private enum Motor {
		case actuator(CMTActuator)
		case system // no motor we can drive
		case dropped // stopped working
	}

	private static let minGap = 0.025

	// Everything below runs on this queue.
	private let queue = DispatchQueue(label: "app.mactweaks.haptics", qos: .userInteractive)
	private var motors: [Int: Motor] = [:]
	private var nextCall = DispatchTime(uptimeNanoseconds: 0)
	private var secondBeat: DispatchWorkItem?
	private var strength = 0

	func feel(_ haptic: Haptic, on deviceID: Int) {
		// Taken here, so movement that came in while the queue was busy is dropped too.
		let arrival = DispatchTime.now()
		queue.async { [self] in
			switch motor(for: deviceID) {
			case .actuator:
				if haptic.isMovement, arrival < nextCall { return }

				play(haptic.beats, on: deviceID)
			case .system:
				let pattern: NSHapticFeedbackManager.FeedbackPattern = haptic.isMovement ? .levelChange : .generic
				DispatchQueue.main.async { NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now) }
			case .dropped: break
			}
		}
	}

	/// `Config.hapticStrength`. The system's own haptics have no strengths, so it changes nothing for those.
	func setStrength(_ strength: Int) { queue.async { [self] in self.strength = strength } }

	/// Plays a sample on every connected trackpad with a motor.
	func playSample() {
		queue.async { [self] in
			for device in CMTCopyDevices() as? [CMTDevice] ?? [] where CMTDeviceSupportsActuation(device) {
				feel(.confirm, on: Int(bitPattern: UInt(CMTDeviceGetID(device))))
			}
		}
	}

	/// A second beat still to come would feel like part of the new touch.
	func touchBegan() { queue.async { [self] in secondBeat?.cancel() } }

	/// Gives trackpads whose motor failed another chance.
	func keyPressed() {
		queue.async { [self] in
			motors = motors.filter { if case .actuator = $0.value { true } else { false } }
		}
	}

	/// Returns once every motor is closed.
	func close() {
		queue.sync {
			secondBeat?.cancel()
			for case .actuator(let actuator) in motors.values { CMTActuatorClose(actuator) }
			motors = [:]
		}
	}

	private func play(_ beats: Beats, on deviceID: Int) {
		secondBeat?.cancel()
		strike(beats.first, on: deviceID)
		guard let (actuation, delay) = beats.second else { return }

		let beat = DispatchWorkItem { [weak self] in self?.strike(actuation, on: deviceID) }
		secondBeat = beat
		queue.asyncAfter(deadline: .now() + delay, execute: beat)
	}

	private func strike(_ actuation: Actuation, on deviceID: Int) {
		guard case .actuator(let actuator) = motors[deviceID] else { return }

		let actuation = actuation.adjusted(by: strength)
		if actuate(actuator, actuation) { return }
		CMTActuatorClose(actuator)
		guard let reopened = Self.open(deviceID), actuate(reopened, actuation) else { return motors[deviceID] = .dropped }

		motors[deviceID] = .actuator(reopened)
	}

	private func actuate(_ actuator: CMTActuator, _ actuation: Actuation) -> Bool {
		let now = DispatchTime.now()
		if now < nextCall { Thread.sleep(forTimeInterval: Double(nextCall.uptimeNanoseconds - now.uptimeNanoseconds) / 1e9) }
		nextCall = .now() + Self.minGap
		return CMTActuatorActuate(actuator, actuation.rawValue)
	}

	private func motor(for deviceID: Int) -> Motor {
		if let motor = motors[deviceID] { return motor }

		let motor = Self.hasMotor(deviceID) ? Self.open(deviceID).map(Motor.actuator) ?? .system : .system
		motors[deviceID] = motor
		return motor
	}

	private static func hasMotor(_ deviceID: Int) -> Bool {
		let devices = CMTCopyDevices() as? [CMTDevice] ?? []
		return devices.contains { CMTDeviceGetID($0) == UInt64(bitPattern: Int64(deviceID)) && CMTDeviceSupportsActuation($0) }
	}

	private static func open(_ deviceID: Int) -> CMTActuator? {
		guard let actuator = CMTActuatorCreate(UInt64(bitPattern: Int64(deviceID))), CMTActuatorOpen(actuator) else { return nil }

		return actuator
	}
}

private typealias Beats = (first: Actuation, second: (Actuation, delay: TimeInterval)?)

private extension Haptic {
	/// Only worth feeling at the moment it happens.
	var isMovement: Bool {
		switch self {
		case .texture, .step: true
		case .select, .cancel, .confirm, .limit, .success, .failure: false
		}
	}

	var beats: Beats {
		switch self {
		case .texture, .cancel: (.soft, nil)
		case .step(..<0.25): (.soft, nil)
		case .step(..<0.5), .select: (.weak, nil)
		case .step(..<0.75), .confirm: (.clear, nil)
		case .step: (.strong, nil)
		case .limit: (.strong, (.strong, 0.07))
		case .success: (.clear, (.strong, 0.09))
		case .failure: (.weak, (.weak, 0.06))
		}
	}
}
