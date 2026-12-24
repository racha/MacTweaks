import CoreGraphics
import Foundation

/// Turns touch frames, key changes and clicks into pad actions. Main thread only. It owns no timers and never reads a clock.
public final class PadEngine {
	/// Takes effect once every finger is off the trackpad, or right away while the key is up.
	public var layout = Layout.everything {
		didSet {
			adoptLayout()
			publish()
		}
	}
	public var hapticsEnabled = true
	/// `Config.hapticSpacing`. Takes effect with the next touch.
	public var hapticSpacing = 0
	public var onStateChange: ((PadState) -> Void)?
	/// Teach mode: finished strokes go here, no matching. Points are aspect-corrected (x × aspect), like shape samples.
	public var strokeCapture: (([CGPoint]) -> Void)? {
		didSet {
			// A touch that began in one mode must not finish in the other.
			guard (oldValue == nil) != (strokeCapture == nil), let touch else { return }

			block(touch.deviceID)
			publish()
		}
	}
	public private(set) var state: PadState

	/// Replaceable so engine tests don't depend on how strokes are scored.
	var match = StrokeRecognizer().match

	// How far a finger has to go before the chosen button changes, so one resting on a border can't flicker.
	private static let buttonBorderGive = 0.01
	private static let topRowGive = 0.04
	private static let lateClickWindow = 0.3
	fileprivate static let strokeMinPath = 0.04
	// Without it, sensor noise under a resting finger would add up to a "moved" stroke.
	private static let strokePointSpacing = 0.005

	/// Scales the distance between bumps that are only feel, by `hapticSpacing`.
	private static let notchScales = [-2: 2.0, -1: 1.5, 0: 1, 1: 0.7, 2: 0.5]

	private let performer: ActionPerforming
	private let pointer: PointerControlling

	/// The layout in use. It can lag behind `layout` until the finger lifts.
	public private(set) var activeLayout: Layout
	private var held = false
	private var isFrozen = false
	private var touch: Touch? // the one finger the pad is following
	private var down: Set<Int> = [] // devices with fingers on them, tracked with the key up too
	private var blocked: Set<Int> = [] // devices whose fingers belong to the Mac until they all lift
	private var lastLift: (time: TimeInterval, click: ClickDecision)?
	private var press: ClickDecision? // set from mouse down to mouse up
	private var result: StrokeResult?
	private var haptic: Haptic? // the strongest one of the current frame

	public init(performer: ActionPerforming, pointer: PointerControlling) {
		self.performer = performer
		self.pointer = pointer
		activeLayout = layout
		state = PadState(layoutName: activeLayout.name)
	}

	public func keyChanged(held: Bool) {
		guard held != self.held else { return }

		self.held = held
		result = nil
		lastLift = nil
		dropTouch()
		blocked = down
		adoptLayout()
		publish()
	}

	public func touches(_ frame: TouchFrame) {
		let (device, time, contacts) = (frame.deviceID, frame.time, frame.touches)
		defer { sendHaptic(on: device) }
		guard let finger = contacts.first else {
			lifted(device, time: time)
			return publish()
		}

		// One finger replaced another between two frames: the first one did lift.
		if let touch, touch.deviceID == device, contacts.count == 1, touch.id != finger.id { lifted(device, time: time) }

		let isFresh = down.insert(device).inserted
		guard held else { return }

		if isFresh { result = nil }
		if contacts.count > 1 {
			block(device)
		} else if touch?.deviceID == device {
			move(to: finger, aspect: frame.aspect)
		} else if isFresh, touch == nil, blocked.isEmpty {
			begin(finger, in: frame)
		} else {
			block(device)
		}
		publish()
	}

	public func mouseDown(time: TimeInterval) -> ClickDecision {
		let decision = clickDecision(time: time)
		press = decision
		publish()
		return decision
	}

	public func mouseUp(time: TimeInterval) -> ClickDecision {
		let decision = press ?? .passThrough
		press = nil
		if let touch, touch.isPressed {
			self.touch?.isPressed = false
			// No haptic: the trackpad already clicked.
			if runButton(of: touch) { self.touch?.hasFired = true }
		}
		publish()
		return decision
	}

	// MARK: Touch lifetime

	private func begin(_ finger: TouchPoint, in frame: TouchFrame) {
		let point = CGPoint(x: finger.x, y: finger.y)
		let zone = zone(at: point)
		guard zone != .passthrough else { return block(frame.deviceID) }

		lastLift = nil
		let notchScale = Self.notchScales[hapticSpacing] ?? 1
		var touch = Touch(
			deviceID: frame.deviceID, id: finger.id, start: point, aspect: frame.aspect, zone: zone, point: point,
			texture: Notches(size: Touch.drawingTexture * notchScale)
		)
		if zone == .draw { touch.addToStroke(point, aspect: frame.aspect, spacing: Self.strokePointSpacing) }
		if case .slider(let edge) = zone, strokeCapture == nil, let action = activeLayout.slider(on: edge) {
			let track = PadGeometry.rect(for: zone, in: activeLayout)
			let level = performer.sliderBegan(action).map { min(max($0, 0), 1) }
			touch.slider = Slider(
				action: action, isHorizontal: edge == .bottom, trackLength: edge == .bottom ? track.width : track.height, startLevel: level,
				notchScale: notchScale
			)
			feel(.texture)
		}
		if case .button = zone, strokeCapture == nil { feel(.select) }
		self.touch = touch
	}

	private func move(to finger: TouchPoint, aspect: Double) {
		guard var touch else { return }

		let point = CGPoint(x: finger.x, y: finger.y)
		touch.point = point
		if case .button(let index) = touch.zone { browse(&touch, from: index) }
		if touch.zone == .draw, touch.addToStroke(point, aspect: aspect, spacing: Self.strokePointSpacing) { feel(.texture) }
		let slide = touch.slider?.move(from: touch.start, to: point)
		self.touch = touch
		if let movement = slide?.movement, let action = touch.slider?.action { perform(movement, of: action) }
		if let haptic = slide?.haptic { feel(haptic) }
	}

	/// Chooses the button under the finger, or none once the finger is out of the row.
	private func browse(_ touch: inout Touch, from index: Int) {
		let (x, wasInside, isTeaching) = (touch.point.x, touch.isInside, strokeCapture != nil)
		touch.isInside = touch.point.y > PadGeometry.topRowY - (wasInside ? Self.topRowGive : 0)
		guard touch.isInside else {
			if wasInside, !isTeaching { feel(.cancel) }
			return
		}

		let area = PadGeometry.rect(for: touch.zone, in: activeLayout).insetBy(dx: -Self.buttonBorderGive, dy: 0)
		let stays = wasInside && x > area.minX && x < area.maxX
		let chosen = stays ? index : PadGeometry.buttonIndex(at: x, in: activeLayout)
		guard chosen != index || !wasInside else { return }

		if chosen != index {
			touch.zone = .button(chosen)
			touch.hasFired = false
		}
		if !isTeaching { feel(.select) }
	}

	/// False when no button is chosen or the chosen one already ran.
	private func runButton(of touch: Touch) -> Bool {
		guard case .button(let index) = touch.zone, touch.isInside, !touch.hasFired, strokeCapture == nil else { return false }

		performer.perform(activeLayout.buttons[index].action)
		return true
	}

	private func perform(_ movement: Slider.Movement, of action: SliderAction) {
		switch movement {
		case .scroll(let deltaPixels, let horizontal): performer.sliderScroll(deltaPixels: deltaPixels, horizontal: horizontal)
		case .level(let level): performer.sliderSet(action, level: level)
		case .steps(let steps): for _ in 0..<abs(steps) { performer.sliderStep(action, direction: steps.signum()) }
		}
	}

	private func lifted(_ device: Int, time: TimeInterval) {
		down.remove(device)
		blocked.remove(device)
		if let touch, touch.deviceID == device {
			dropTouch()
			finish(touch, time: time)
		}
		adoptLayout()
	}

	private func finish(_ touch: Touch, time: TimeInterval) {
		switch touch.zone {
		case .button:
			lastLift = (time, .swallow)
			// A lift can arrive before the end of its press. That press was already felt.
			if runButton(of: touch), !touch.isPressed { feel(.confirm) }
		case .draw:
			let hasMoved = touch.path > Self.strokeMinPath
			lastLift = (time, hasMoved ? .swallow : .passThroughPlain)
			if hasMoved { finish(stroke: touch.stroke) }
		case .slider, .passthrough: lastLift = (time, .swallow)
		}
	}

	private func finish(stroke: [CGPoint]) {
		if let strokeCapture {
			feel(.confirm)
			return strokeCapture(stroke)
		}

		let shapes = activeLayout.shapes
		guard let match = match(stroke, shapes), let shape = shapes.first(where: { $0.id == match.shapeID }) else {
			feel(.failure)
			return result = .noMatch
		}

		feel(.success)
		result = .matched(shape: shape.name, action: shape.action)
		performer.perform(shape.action)
	}

	/// Hands the device's fingers to the Mac until they all lift.
	private func block(_ device: Int) {
		if touch?.deviceID == device { dropTouch() }
		blocked.insert(device)
		lastLift = nil
	}

	/// The only place a slider ends, so it ends once on every path.
	private func dropTouch() {
		let slider = touch?.slider
		touch = nil
		if let slider { performer.sliderEnded(slider.action) }
	}

	// MARK: Clicks

	private func clickDecision(time: TimeInterval) -> ClickDecision {
		guard held else { return .passThrough }
		guard let touch else {
			guard blocked.isEmpty, let lastLift, time - lastLift.time <= Self.lateClickWindow else { return .passThrough }

			return lastLift.click
		}

		switch touch.zone {
		case .button:
			self.touch?.isPressed = true
			return .swallow
		case .draw where touch.path <= Self.strokeMinPath:
			block(touch.deviceID)
			return .passThroughPlain
		case .draw, .slider, .passthrough: return .swallow
		}
	}

	// MARK: Haptics

	private func feel(_ haptic: Haptic) { if haptic.rank > self.haptic?.rank ?? 0 { self.haptic = haptic } }

	private func sendHaptic(on device: Int) {
		if hapticsEnabled, let haptic { performer.feel(haptic, on: device) }
		haptic = nil
	}

	// MARK: State

	private func zone(at point: CGPoint) -> PadZone {
		guard strokeCapture != nil else { return PadGeometry.zone(at: point, in: activeLayout) }

		// Shapes can be taught while the layout's drawing part is off.
		var layout = activeLayout
		layout.drawEnabled = true
		return PadGeometry.zone(at: point, in: layout)
	}

	private func adoptLayout() { if !held || down.isEmpty { activeLayout = layout } }

	private func publish() {
		let macHasPress = press != nil && press != .swallow
		let shouldFreeze = held && !macHasPress && (touch != nil || blocked.isEmpty)
		if shouldFreeze != isFrozen {
			isFrozen = shouldFreeze
			pointer.setFrozen(shouldFreeze)
		}

		var next = PadState(held: held, layoutName: activeLayout.name, result: result)
		if let touch {
			next.finger = touch.point
			next.zone = touch.zone
			next.sliderLevel = touch.slider?.level
			next.sliderSteps = touch.slider?.steps ?? 0
			next.stroke = touch.stroke
			next.aspect = touch.aspect
			if case .button(let index) = touch.zone, touch.isInside { next.pressedButton = index }
		}
		guard next != state else { return }

		state = next
		onStateChange?(next)
	}
}

private struct Touch {
	static let drawingTexture = 0.06

	let deviceID: Int
	let id: Int
	let start: CGPoint
	let aspect: Double
	var zone: PadZone // only ever changes from one button to another
	var point: CGPoint
	var isInside = true // false while a button touch is out of the row
	var isPressed = false // a click that began on a button has not ended yet
	var hasFired = false // the chosen button already ran from a press
	var stroke: [CGPoint] = []
	var path = 0.0
	var slider: Slider?
	var texture: Notches

	/// True each time the stroke has grown enough to be felt.
	@discardableResult
	mutating func addToStroke(_ point: CGPoint, aspect: Double, spacing: Double) -> Bool {
		let corrected = CGPoint(x: point.x * aspect, y: point.y)
		guard let last = stroke.last else {
			stroke.append(corrected)
			return false
		}

		let distance = hypot(corrected.x - last.x, corrected.y - last.y)
		guard distance >= spacing else { return false }

		stroke.append(corrected)
		path += distance
		// A finger that hasn't moved enough for a stroke feels nothing.
		return path > PadEngine.strokeMinPath && texture.advance(to: path) != 0
	}
}

private struct Slider {
	enum Movement { case scroll(deltaPixels: Double, horizontal: Bool), level(Double), steps(Int) }

	private static let scrollPixelsPerTravel = 1200.0
	private static let minLevelChange = 0.005
	private static let levelNotch = 0.05
	private static let levelKeyTravel = 1.0 / 16 // what one press of a volume or brightness key changes
	private static let stepTravel = 0.08
	private static let fullStrengthTravel = 0.5
	private static let scrollTexture = 0.03
	private static let playbackTexture = 0.015
	private static let playbackStep = Haptic.step(0.4)

	let action: SliderAction
	let isHorizontal: Bool
	let trackLength: Double
	let startLevel: Double?
	private(set) var level: Double?
	private(set) var steps = 0
	private var lastSet: Double
	private var lastTravel = 0.0
	private var notches: Notches
	private var texture: Notches
	private var limit: Notches? // from the end that was reached last, until the finger has left it

	init(action: SliderAction, isHorizontal: Bool, trackLength: Double, startLevel: Double?, notchScale: Double) {
		let start = action.isLevel ? startLevel : nil
		self.action = action
		self.isHorizontal = isHorizontal
		self.trackLength = trackLength
		self.startLevel = start
		level = start
		lastSet = start ?? 0
		notches = Notches(size: start != nil ? Self.levelNotch * notchScale : action.isLevel ? Self.levelKeyTravel : Self.stepTravel, last: start ?? 0)
		texture = Notches(size: (action == .scroll ? Self.scrollTexture : Self.playbackTexture) * notchScale)
		if let start, start == 0 || start == 1 { limit = Notches(size: Self.levelNotch, last: start) }
	}

	mutating func move(from start: CGPoint, to point: CGPoint) -> (movement: Movement?, haptic: Haptic?) {
		let travel = isHorizontal ? point.x - start.x : point.y - start.y
		defer { lastTravel = travel }
		if action == .scroll {
			guard travel != lastTravel else { return (nil, nil) }

			let movement = Movement.scroll(deltaPixels: (travel - lastTravel) * Self.scrollPixelsPerTravel, horizontal: isHorizontal)
			return (movement, texture.advance(to: travel) == 0 ? nil : .texture)
		}
		guard let startLevel else {
			let count = notches.advance(to: travel)
			steps += count
			guard action == .trackPosition else { return (.steps(count), count == 0 ? nil : .step(min(abs(travel) / Self.fullStrengthTravel, 1))) }

			let hasTexture = texture.advance(to: travel) != 0
			return (.steps(count), count != 0 ? Self.playbackStep : hasTexture ? .texture : nil)
		}

		let next = min(max(startLevel + travel / trackLength, 0), 1)
		level = next
		// The ends always count, or a slow slide could stop just short of silent or full.
		let isAtEnd = next == 0 || next == 1
		let isWorthSetting = abs(next - lastSet) >= Self.minLevelChange || (next != lastSet && isAtEnd)
		if isWorthSetting { lastSet = next }
		return (isWorthSetting ? .level(next) : nil, levelHaptic(at: next, isAtEnd: isAtEnd))
	}

	private mutating func levelHaptic(at level: Double, isAtEnd: Bool) -> Haptic? {
		let hasStepped = notches.advance(to: level) != 0
		// Only this distance counts as leaving the end, or a finger resting right there would feel it over and over.
		if limit?.advance(to: level) ?? 0 != 0 { limit = nil }
		guard isAtEnd, limit == nil else { return hasStepped ? .step(level) : nil }

		limit = Notches(size: Self.levelNotch, last: level)
		notches.last = level
		return .limit
	}
}

/// Counts whole notches from the last one, so a finger resting on a boundary can't chatter.
private struct Notches {
	// Keeps binary rounding from losing a notch that was reached exactly.
	private static let tolerance = 1e-6

	let size: Double
	var last = 0.0

	mutating func advance(to value: Double) -> Int {
		let distance = (value - last) / size
		let count = Int(distance + (distance < 0 ? -Self.tolerance : Self.tolerance))
		last += Double(count) * size
		return count
	}
}

private extension Haptic {
	/// The strongest meaning wins when one frame has several.
	var rank: Int {
		switch self {
		case .texture: 1
		case .step: 2
		case .select: 3
		case .cancel: 4
		case .confirm: 5
		case .failure: 6
		case .success: 7
		case .limit: 8
		}
	}
}

private extension SliderAction {
	var isLevel: Bool { self == .volume || self == .brightness || self == .keyboardBrightness }
}

private extension Layout {
	func slider(on edge: PadEdge) -> SliderAction? {
		switch edge {
		case .left: left
		case .right: right
		case .bottom: bottom
		}
	}
}

// Used by the event tap. They live here because the flag bits are internal to this module.
extension ActivationKey {
	/// The flags without this key. A modifier's shared flag stays when its other side is also held.
	public func removed(from rawFlags: UInt64) -> UInt64 {
		var flags = rawFlags
		for key in keys {
			let (left, right, aggregate) = key.kind.flagBits
			if key.side != .right { flags &= ~left }
			if key.side != .left { flags &= ~right }
			if flags & (left | right) == 0 { flags &= ~aggregate }
		}
		return flags
	}

	/// Like `matches`, but a snapshot that carries no side bits counts as still down instead of ending a hold by mistake.
	public func mayBeDown(rawFlags: UInt64) -> Bool {
		keys.allSatisfy { key in
			let (left, right, aggregate) = key.kind.flagBits
			return key.isDown(in: rawFlags) || (rawFlags & aggregate != 0 && rawFlags & (left | right) == 0)
		}
	}
}
