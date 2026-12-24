import MacTweaksCore
import SwiftUI

enum PadMetrics {
	/// The drawn pad's width / height, whatever trackpad is in use, so nothing changes size between touches.
	static let aspect = 1.6
}

/// A stroke with its origin at the bottom left.
struct StrokeTrail: SwiftUI.Shape {
	let points: [CGPoint]
	/// The trackpad's aspect, which stroke x values are multiplied by, to keep the stroke's place on the pad. Nil scales the stroke to fill the frame.
	var aspect: Double?

	func path(in rect: CGRect) -> Path {
		Path { path in path.addLines(points.map(aspect.map { place(in: rect, aspect: $0) } ?? fit(in: rect))) }
	}

	private func place(in rect: CGRect, aspect: Double) -> (CGPoint) -> CGPoint {
		{ CGPoint(x: rect.minX + $0.x / aspect * rect.width, y: rect.maxY - $0.y * rect.height) }
	}

	private func fit(in rect: CGRect) -> (CGPoint) -> CGPoint {
		let bounds = Path { $0.addLines(points) }.boundingRect
		let scale = min(rect.width / max(bounds.width, .ulpOfOne), rect.height / max(bounds.height, .ulpOfOne))
		return { CGPoint(x: rect.midX + ($0.x - bounds.midX) * scale, y: rect.midY - ($0.y - bounds.midY) * scale) }
	}
}

/// The pad as the engine sees it. Used by the settings window and the whole-pad HUD.
struct PadDiagram: View {
	static let cornerRadius = 10.0
	private static let gap = 3.0
	private static let titleMinWidth = 64.0

	let layout: Layout
	var selection: PadZone?
	var state = PadState()
	var onSelect: ((PadZone) -> Void)?

	@Environment(\.colorSchemeContrast) private var contrast

	var body: some View {
		GeometryReader { proxy in
			let size = proxy.size
			ZStack(alignment: .topLeading) {
				if layout.buttonsEnabled, !layout.buttons.isEmpty {
					ForEach(Array(layout.buttons.enumerated()), id: \.element.id) { index, button in
						part(.button(index), in: size, isOn: true, name: "Button \(index + 1), \(button.title)") { buttonLabel(button, width: $0.width) }
					}
				} else {
					part(.button(0), in: size, isOn: false, name: "Top buttons, off") { _ in offLabel }
				}

				ForEach([PadEdge.left, .right, .bottom], id: \.self) { slider($0, in: size) }

				part(.draw, in: size, isOn: layout.drawEnabled, name: layout.drawEnabled ? "Drawing area" : "Drawing area, off") { _ in drawLabel }

				StrokeTrail(points: state.stroke, aspect: state.aspect)
					.stroke(Color.accentColor, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
					.allowsHitTesting(false)

				if let finger = state.finger { fingerDot.position(x: finger.x * size.width, y: (1 - finger.y) * size.height) }
			}
		}
		.aspectRatio(PadMetrics.aspect, contentMode: .fit)
	}

	/// The whole top row stands in for the buttons while they are off.
	static func area(of zone: PadZone, in layout: Layout) -> CGRect {
		if case .button = zone, !layout.buttonsEnabled || layout.buttons.isEmpty {
			return CGRect(x: 0, y: PadGeometry.topRowY, width: 1, height: 1 - PadGeometry.topRowY)
		}
		return PadGeometry.rect(for: zone, in: layout)
	}

	private var offLabel: some View { Text("Off").font(.caption) }

	private var fingerDot: some View {
		Circle()
			.fill(Color.accentColor)
			.stroke(.white, lineWidth: 2)
			.frame(width: 16, height: 16)
			.shadow(radius: 2)
			.allowsHitTesting(false)
	}

	@ViewBuilder
	private var drawLabel: some View {
		if let result = state.result {
			ResultLabel(result: result).font(.headline)
		} else if !layout.drawEnabled {
			offLabel
		} else if state.stroke.isEmpty {
			Label(layout.shapes.isEmpty ? "No shapes yet" : "Draw a shape", systemImage: "scribble")
		}
	}

	private func buttonLabel(_ button: PadButton, width: Double) -> some View {
		VStack(spacing: 3) {
			Image(systemName: button.symbol).font(.title3)
			if width >= Self.titleMinWidth, !button.title.isEmpty { Text(button.title).font(.caption).lineLimit(1).minimumScaleFactor(0.8) }
		}
		.padding(.horizontal, 2)
	}

	private func slider(_ edge: PadEdge, in size: CGSize) -> some View {
		let action = layout[edge]
		let name = "\(edge.title), \(action.map(ActionCatalog.title) ?? "off")"
		return part(.slider(edge), in: size, isOn: action != nil, name: name) { _ in
			if let action { Image(systemName: ActionCatalog.symbol(action)).font(.title3) } else { offLabel }
		}
	}

	private func part(_ zone: PadZone, in size: CGSize, isOn: Bool, name: String, @ViewBuilder label: (CGSize) -> some View) -> some View {
		let area = Self.area(of: zone, in: layout)
		let frame = CGSize(width: area.width * size.width - 2 * Self.gap, height: area.height * size.height - 2 * Self.gap)
		// The clear layer keeps the part visible while its label is empty.
		let face = ZStack { Color.clear; label(frame) }
			.frame(width: max(frame.width, 0), height: max(frame.height, 0))
			.background { background(zone, isOn: isOn, height: frame.height) }
			.foregroundStyle(isPressed(zone) ? AnyShapeStyle(Color(nsColor: .alternateSelectedControlTextColor)) : isOn ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
			.contentShape(.rect)

		return Group {
			if let onSelect {
				Button { onSelect(zone) } label: { face }
					.buttonStyle(.plain)
					.accessibilityAddTraits(selection == zone ? .isSelected : [])
			} else {
				face
			}
		}
		.accessibilityLabel(name)
		.offset(x: area.minX * size.width + Self.gap, y: (1 - area.maxY) * size.height + Self.gap)
	}

	private func isPressed(_ zone: PadZone) -> Bool { state.pressedButton.map { zone == .button($0) } ?? false }

	private func background(_ zone: PadZone, isOn: Bool, height: Double) -> some View {
		let outline = RoundedRectangle(cornerRadius: Self.cornerRadius)
		let isTouched = state.zone == zone
		return ZStack {
			outline.fill(selection == zone ? AnyShapeStyle(Color.accentColor.opacity(0.18)) : AnyShapeStyle(.quaternary.opacity(isOn ? 0.7 : 0.3)))
			if isTouched, zone != .draw { outline.fill(Color.accentColor.opacity(isPressed(zone) ? 1 : 0.25)) }
			if isTouched, case .slider(let edge) = zone, let level = state.sliderLevel { levelFill(level, edge: edge) }
			if contrast == .increased { outline.strokeBorder(.secondary) }
			if selection == zone { outline.strokeBorder(Color.accentColor, lineWidth: 2) }
		}
		.clipShape(outline)
	}

	private func levelFill(_ level: Double, edge: PadEdge) -> some View {
		Rectangle()
			.fill(Color.accentColor.opacity(0.7))
			.scaleEffect(x: edge == .bottom ? level : 1, y: edge == .bottom ? 1 : level, anchor: .bottomLeading)
	}
}

/// "Circle → Mission Control", or that nothing matched.
struct ResultLabel: View {
	let result: StrokeResult

	var body: some View {
		switch result {
		case .matched(let shape, let action): Label("\(shape) → \(ActionCatalog.label(action))", systemImage: ActionCatalog.info(action).symbol)
		case .noMatch: Label("No match", systemImage: "questionmark")
		}
	}
}

extension PadEdge {
	var title: String {
		switch self {
		case .left: "Left edge"
		case .right: "Right edge"
		case .bottom: "Bottom edge"
		}
	}
}
