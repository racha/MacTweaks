public protocol ActionPerforming: AnyObject {
	func perform(_ action: PadAction)
	func sliderBegan(_ action: SliderAction) -> Double? // current level for level actions, else nil
	func sliderSet(_ action: SliderAction, level: Double)
	func sliderScroll(deltaPixels: Double, horizontal: Bool)
	func sliderStep(_ action: SliderAction, direction: Int) // +1 up/right, -1 down/left
	func sliderEnded(_ action: SliderAction)
	func feel(_ haptic: Haptic, on deviceID: Int)
}

/// What the finger should feel. The engine decides what and when, the performer how.
public enum Haptic: Equatable {
	case texture // softest, for movement without steps
	case step(Double) // 0...1, weak to strong
	case select, cancel, confirm
	case limit // an end was reached
	case success, failure
}

public protocol PointerControlling: AnyObject { func setFrozen(_ frozen: Bool) }
