import MacTweaksCore
import SwiftUI

enum HUDContent: Equatable {
	case slider(SliderAction, edge: PadEdge, level: Double?, steps: Int)
	case buttons(Layout, active: Int, isLit: Bool)
	case stroke([CGPoint], aspect: Double)
	case result(StrokeResult)
	case wholePad(Layout, PadState)

	/// What the small indicator shows for a live touch. Nil when no pad part is touched.
	init?(touch state: PadState, layout: Layout) {
		guard state.finger != nil, let zone = state.zone else { return nil }

		switch zone {
		case .slider(let edge):
			guard let action = layout[edge] else { return nil }
			self = .slider(action, edge: edge, level: state.sliderLevel, steps: state.sliderSteps)
		case .button(let index): self = .buttons(layout, active: index, isLit: state.pressedButton == index)
		case .draw: self = .stroke(state.stroke, aspect: state.aspect)
		case .passthrough: return nil
		}
	}
}

struct HUDView: View {
	private static let wholePadWidth = 440.0

	let content: HUDContent

	var body: some View {
		Group {
			switch content {
			case .slider(let action, let edge, let level, let steps): HUDSlider(action: action, edge: edge, level: level, steps: steps)
			case .buttons(let layout, let active, let isLit): HUDButtonRow(layout: layout, active: active, isLit: isLit)
			case .stroke(let points, let aspect): HUDStroke(points: points, aspect: aspect)
			case .result(let result): ResultLabel(result: result).font(.headline).lineLimit(1).frame(width: 260, height: 24)
			case .wholePad(let layout, let state): PadDiagram(layout: layout, state: state).frame(width: Self.wholePadWidth)
			}
		}
		.padding(14)
		.fixedSize()
	}
}

private struct HUDSlider: View {
	private static let barWidth = 150.0

	let action: SliderAction
	let edge: PadEdge
	let level: Double?
	let steps: Int

	var body: some View {
		HStack(spacing: 12) {
			Image(systemName: ActionCatalog.symbol(action)).font(.title3).frame(width: 28)

			if let level {
				Capsule()
					.fill(.quaternary)
					.overlay(alignment: .leading) { Rectangle().fill(Color.accentColor).frame(width: Self.barWidth * level) }
					.clipShape(.capsule)
					.frame(width: Self.barWidth, height: 8)

				Text(level, format: .percent.precision(.fractionLength(0))).monospacedDigit().frame(width: 46, alignment: .trailing)
			} else {
				Text(ActionCatalog.title(action)).lineLimit(1).frame(width: Self.barWidth, alignment: .leading)

				HStack(spacing: 6) {
					arrow(edge == .bottom ? "arrowtriangle.left.fill" : "arrowtriangle.down.fill", isLit: steps < 0)
					arrow(edge == .bottom ? "arrowtriangle.right.fill" : "arrowtriangle.up.fill", isLit: steps > 0)
				}
				.frame(width: 46, alignment: .trailing)
			}
		}
		.font(.headline)
		.frame(height: 24)
		.accessibilityElement(children: .combine)
	}

	private func arrow(_ symbol: String, isLit: Bool) -> some View {
		Image(systemName: symbol).foregroundStyle(isLit ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.tertiary))
	}
}

private struct HUDButtonRow: View {
	private static let minimumWidth = 240.0
	private static let widthPerButton = 42.0

	let layout: Layout
	let active: Int
	/// False once the finger has slid off the button, because lifting then does nothing.
	let isLit: Bool

	var body: some View {
		let buttons = layout.buttons
		let width = max(Self.minimumWidth, Double(buttons.count) * Self.widthPerButton)
		VStack(spacing: 8) {
			HStack(spacing: 0) {
				ForEach(Array(buttons.enumerated()), id: \.element.id) { index, button in
					cell(button, isLit: isLit && index == active).frame(width: PadGeometry.rect(for: .button(index), in: layout).width * width)
				}
			}

			Text(buttons.indices.contains(active) ? caption(buttons[active]) : "").font(.callout.weight(.medium)).lineLimit(1).frame(width: width, height: 16)
		}
	}

	private func caption(_ button: PadButton) -> String {
		guard isLit else { return "Release to cancel" }
		return button.title.isEmpty ? ActionCatalog.label(button.action) : button.title
	}

	private func cell(_ button: PadButton, isLit: Bool) -> some View {
		Image(systemName: button.symbol)
			.font(.title3)
			.foregroundStyle(isLit ? AnyShapeStyle(Color(nsColor: .alternateSelectedControlTextColor)) : AnyShapeStyle(.primary))
			.frame(maxWidth: .infinity, minHeight: 34)
			.background(isLit ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary), in: .rect(cornerRadius: 8))
			.padding(.horizontal, 2)
	}
}

private struct HUDStroke: View {
	private static let height = 110.0

	let points: [CGPoint]
	let aspect: Double

	var body: some View {
		StrokeTrail(points: points, aspect: aspect)
			.stroke(Color.accentColor, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
			.frame(width: Self.height * PadMetrics.aspect, height: Self.height)
			.accessibilityLabel("Drawing")
	}
}
