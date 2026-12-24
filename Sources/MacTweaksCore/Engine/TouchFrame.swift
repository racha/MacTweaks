import Foundation

/// Normalised 0...1, origin bottom-left.
public struct TouchPoint {
	public var id: Int
	public var x: Double
	public var y: Double

	public init(id: Int = 0, x: Double, y: Double) {
		self.id = id
		self.x = x
		self.y = y
	}
}

public struct TouchFrame {
	public var deviceID: Int
	public var time: TimeInterval // ProcessInfo.systemUptime clock
	public var aspect: Double // surface width / height
	public var touches: [TouchPoint]

	public init(deviceID: Int = 0, time: TimeInterval, aspect: Double = 1.6, touches: [TouchPoint] = []) {
		self.deviceID = deviceID
		self.time = time
		self.aspect = aspect
		self.touches = touches
	}
}
