import CoreGraphics

public enum PadEdge { case left, right, bottom }

public enum PadZone: Equatable { case button(Int), slider(PadEdge), draw, passthrough }

public enum StrokeResult: Equatable { case matched(shape: String, action: PadAction), noMatch }

public enum ClickDecision { case swallow, passThrough, passThroughPlain } // Plain = strip activation-key flags

public struct PadState: Equatable {
	public var held: Bool
	public var layoutName: String
	public var finger: CGPoint?
	public var zone: PadZone?
	public var sliderLevel: Double?
	public var sliderSteps: Int
	public var pressedButton: Int?
	public var stroke: [CGPoint] // x × aspect, y
	public var aspect: Double // of the trackpad in use; divide stroke x by it to draw on the pad
	public var result: StrokeResult?

	public init(
		held: Bool = false, layoutName: String = "", finger: CGPoint? = nil, zone: PadZone? = nil,
		sliderLevel: Double? = nil, sliderSteps: Int = 0, pressedButton: Int? = nil,
		stroke: [CGPoint] = [], aspect: Double = 1.6, result: StrokeResult? = nil
	) {
		self.held = held
		self.layoutName = layoutName
		self.finger = finger
		self.zone = zone
		self.sliderLevel = sliderLevel
		self.sliderSteps = sliderSteps
		self.pressedButton = pressedButton
		self.stroke = stroke
		self.aspect = aspect
		self.result = result
	}
}
