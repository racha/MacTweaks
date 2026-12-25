import AppKit
import MacTweaksCore
import SwiftUI

/// The chosen layout as a trackpad. A click on a part opens its settings.
struct PadView: View {
	private static let gap = 7.0
	private static let margin = 11.0
	private static let radius = 25.0
	private static let buttonHeight = 72.0
	private static let edgeWidth = 58.0
	private static let bottomHeight = 46.0
	private static let maxShapes = 3

	let layout: Layout
	@Binding var selection: PadSelection

	@Environment(\.settingsColors) private var colors

	var body: some View {
		let shape = RoundedRectangle(cornerRadius: Self.radius)
		VStack(spacing: Self.gap) {
			buttons.frame(height: Self.buttonHeight)

			HStack(spacing: Self.gap) {
				sideEdge(.left)

				middle

				sideEdge(.right)
			}

			bottomEdge.frame(height: Self.bottomHeight)
		}
		.padding(Self.margin)
		.background {
			ZStack {
				OuterShadow(radius: Self.radius, blur: 36, y: 22, inset: 20)
				shape.fill(colors.pad)
				shape.strokeBorder(colors.line)
				Crescent(radius: Self.radius).fill(colors.edge)
			}
		}
		.accessibilityElement(children: .contain)
		.accessibilityLabel("Your pad")
		.keyboardFocus(radius: Self.radius)
		.onMoveCommand { if let zone = selectedZone, let next = Self.neighbor(of: zone, $0, in: layout) { select(next) } }
	}

	// MARK: Parts

	private var hasButtons: Bool { layout.buttonsEnabled && !layout.buttons.isEmpty }

	private var buttons: some View {
		GeometryReader { proxy in
			let width = proxy.size.width - Self.gap * Double(max(layout.buttons.count - 1, 0))
			HStack(spacing: Self.gap) {
				if hasButtons {
					let widths = layout.buttons.indices.map { PadGeometry.rect(for: .button($0), in: layout).width * width }
					let isTight = zip(layout.buttons, widths).contains { ButtonFace.width(of: $0.title) > $1 - 2 * ButtonFace.margin }
					ForEach(Array(layout.buttons.enumerated()), id: \.element.id) { index, button in
						part(.button(index), isOn: true, name: "Button \(index + 1), \(button.title)") { ButtonFace(button: button, isTight: isTight) }
							.frame(width: max(widths[index], 0))
							.help(button.title)
					}
				} else {
					part(.button(0), isOn: false, name: "Top buttons, off") { Text("Top buttons are off").text(12).foregroundStyle(colors.soft) }
				}
			}
		}
	}

	private func sideEdge(_ edge: PadEdge) -> some View {
		let action = layout[edge]
		return part(.slider(edge), isOn: action != nil, name: "\(edge.title), \(action.map(ActionCatalog.title) ?? "off")") {
			ZStack(alignment: .bottom) {
				Color.clear

				if let action, let level = Self.pictureLevel(action, edge) {
					GeometryReader { proxy in colors.level.frame(height: proxy.size.height * level).frame(maxHeight: .infinity, alignment: .bottom) }
				}

				Group {
					if let action { RowSymbol(name: ActionCatalog.symbol(action), size: 16, side: 22) } else { Text("Off").text(12).foregroundStyle(colors.secondary) }
				}
				.padding(.bottom, 16)
			}
		}
		.frame(width: Self.edgeWidth)
		.help(action.map(ActionCatalog.title) ?? "\(edge.title) is off")
	}

	private var bottomEdge: some View {
		let name = layout.bottom.map(ActionCatalog.title)
		return part(.slider(.bottom), isOn: name != nil, name: "Bottom edge, \(name ?? "off")") {
			Text(name ?? "Bottom edge is off").text(12).foregroundStyle(colors.soft)
		}
	}

	private var middle: some View {
		part(.draw, isOn: layout.drawEnabled, name: "Middle, \(layout.drawEnabled ? "shapes" : "off")") {
			Group {
				if !layout.drawEnabled {
					Text("Shapes are off").text(12)
				} else if layout.shapes.isEmpty {
					Text("No shapes yet").text(12)
				} else {
					ViewThatFits(in: .horizontal) {
						shapes(side: layout.shapes.count == 1 ? 104 : 62, spacing: 26)

						shapes(side: 44, spacing: 6)
					}
					.padding(.horizontal, 12)
				}
			}
			.foregroundStyle(colors.soft)
		}
	}

	private func shapes(side: Double, spacing: Double) -> some View {
		HStack(spacing: spacing) {
			ForEach(layout.shapes.prefix(Self.maxShapes)) { shape in
				VStack(spacing: 10) {
					ShapeThumbnail(points: shape.samples.first ?? [], side: side, weight: 1.3)
					Text(ActionCatalog.label(shape.action)).text(12).lineLimit(1)
				}
			}

			if layout.shapes.count > Self.maxShapes { Text("+\(layout.shapes.count - Self.maxShapes)").text(12).fixedSize() }
		}
	}

	private func part(_ zone: PadZone, isOn: Bool, name: String, @ViewBuilder label: () -> some View) -> some View {
		let isChosen = zone == selectedZone
		return Button { select(zone) } label: {
			// The clear layer keeps the part's size whatever its label needs.
			Color.clear
				.overlay(content: label)
				.background(isChosen ? colors.picked : isOn ? colors.zone : colors.off)
				.clipShape(.rect(cornerRadius: 14))
				.plate(.clear, radius: 14, ring: isChosen ? 2 : 0)
		}
		.buttonStyle(LiftStyle())
		.accessibilityLabel(name)
		.accessibilityAddTraits(isChosen ? .isSelected : [])
	}

	/// How far an edge for a level is filled. Only a picture, not the Mac's real level.
	private static func pictureLevel(_ action: SliderAction, _ edge: PadEdge) -> Double? {
		switch action {
		case .volume, .brightness, .keyboardBrightness: edge == .left ? 0.46 : 0.64
		default: nil
		}
	}

	// MARK: Choosing

	private var selectedZone: PadZone? {
		switch selection.part {
		case .buttons: .button(hasButtons ? selection.buttonIndex(in: layout) : 0)
		case .edge(let edge): .slider(edge)
		case .shapes: .draw
		case .hold, .vibration, .screen: nil
		}
	}

	private func select(_ zone: PadZone) {
		if let next = PadPart(zone) { selection.part = next }
		if case .button(let index) = zone, layout.buttons.indices.contains(index) { selection.buttonID = layout.buttons[index].id }
	}

	/// The closest part that lies completely on that side.
	static func neighbor(of zone: PadZone, _ direction: MoveCommandDirection, in layout: Layout) -> PadZone? {
		let from = area(of: zone, in: layout)
		let buttons = layout.buttonsEnabled && !layout.buttons.isEmpty ? layout.buttons.indices.map(PadZone.button) : [.button(0)]
		let distances = (buttons + [.slider(.left), .draw, .slider(.right), .slider(.bottom)]).compactMap { zone -> (zone: PadZone, distance: Double)? in
			let area = area(of: zone, in: layout)
			let gap = switch direction {
			case .left: from.minX - area.maxX
			case .right: area.minX - from.maxX
			case .up: area.minY - from.maxY
			case .down: from.minY - area.maxY
			@unknown default: -1.0
			}
			return gap > -0.001 ? (zone, hypot(area.midX - from.midX, area.midY - from.midY)) : nil
		}
		return distances.min { $0.distance < $1.distance }?.zone
	}

	/// Where a part is drawn here, with the origin at the bottom left. The bottom edge is as wide as the pad, unlike on the trackpad.
	private static func area(of zone: PadZone, in layout: Layout) -> CGRect {
		let bottom = PadGeometry.bottomHeight
		switch zone {
		case .slider(.bottom): return CGRect(x: 0, y: 0, width: 1, height: bottom)
		case .slider:
			let area = PadGeometry.rect(for: zone, in: layout)
			return CGRect(x: area.minX, y: bottom, width: area.width, height: area.maxY - bottom)
		default: return PadDiagram.area(of: zone, in: layout)
		}
	}
}

private struct ButtonFace: View {
	static let margin = 4.0

	let button: PadButton
	/// Some title in the row doesn't fit at the normal size, so all of them are small.
	let isTight: Bool

	var body: some View {
		VStack(spacing: 4) {
			RowSymbol(name: button.symbol, size: 16, side: 22)
			if !button.title.isEmpty { Text(button.title).text(isTight ? 10 : 12).lineLimit(1).truncationMode(.tail) }
		}
		.padding(.horizontal, Self.margin)
	}

	static func width(of title: String) -> Double { (title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12)]).width.rounded(.up) }
}

/// The settings that all layouts share, with their values.
struct PadTiles: View {
	static let height = 62.0

	let config: Config
	@Binding var part: PadPart

	var body: some View {
		HStack(spacing: 9) {
			tile(.hold, "Hold", config.activationKey.name) { KeyMark(keys: config.activationKey.keys) }

			tile(.vibration, "Vibration", config.haptics ? VibrationNames.strength(config.hapticStrength) : "Off") { RowSymbol(name: "waveform", size: 22, side: 28) }

			tile(.screen, "On screen", config.indicatorMode.name) { RowSymbol(name: "inset.filled.bottomthird.rectangle", size: 20, side: 28) }
		}
	}

	private func tile(_ target: PadPart, _ title: String, _ value: String, @ViewBuilder icon: () -> some View) -> some View {
		PadTile(title: title, value: value, isChosen: part == target, choose: { part = target }, icon: icon)
	}
}

private struct PadTile<Icon: View>: View {
	let title: String
	let value: String
	let isChosen: Bool
	let choose: () -> Void
	@ViewBuilder let icon: Icon

	@Environment(\.settingsColors) private var colors

	var body: some View {
		Button(action: choose) {
			HStack(spacing: 11) {
				icon

				VStack(alignment: .leading, spacing: 0) {
					Text(title).text(12).foregroundStyle(colors.secondary)
					Text(value).text(13, .semibold)
				}
				.lineLimit(1)
				.minimumScaleFactor(0.8)
			}
			.padding(.leading, 13)
			.padding(.trailing, 4)
			.frame(maxWidth: .infinity, minHeight: PadTiles.height, maxHeight: PadTiles.height, alignment: .leading)
			.plate(isChosen ? colors.picked : colors.card, radius: 15, ring: isChosen ? 2 : 0)
		}
		.buttonStyle(LiftStyle())
		.accessibilityElement(children: .combine)
		.accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
	}
}

private struct KeyMark: View {
	let keys: [ModifierKey]

	@Environment(\.settingsColors) private var colors

	var body: some View {
		Text(keys.map(\.kind.symbol).joined())
			.text(13, .semibold)
			.fixedSize()
			.padding(.horizontal, 4)
			.frame(minWidth: 34, minHeight: 34, maxHeight: 34)
			.background { KeyFace(radius: 9, fill: colors.key) }
			.accessibilityHidden(true)
	}
}

/// A key of a keyboard: raised, with a darker side below.
struct KeyFace: View {
	let radius: Double
	let fill: Color

	@Environment(\.settingsColors) private var colors

	var body: some View {
		let shape = RoundedRectangle(cornerRadius: radius)
		ZStack {
			Crescent(radius: radius, offset: 2, isBelow: true).fill(colors.keyBase)
			shape.fill(fill)
			Crescent(radius: radius).fill(colors.edge)
			shape.strokeBorder(colors.outline)
		}
	}
}

struct ShapeThumbnail: View {
	/// The design draws shapes on a grid this wide, with a margin of 3.
	private static let grid = 22.0

	let points: [CGPoint]
	var side = 20.0
	/// Line width on the grid.
	var weight = 1.8
	var tint: Color?

	@Environment(\.settingsColors) private var colors

	var body: some View {
		StrokeTrail(points: Self.withArrow(points))
			.stroke(tint ?? colors.ring, style: StrokeStyle(lineWidth: max(side * weight / Self.grid, 1.5), lineCap: .round, lineJoin: .round))
			.padding(side * 3 / Self.grid)
			.frame(width: side, height: side)
			.accessibilityHidden(true)
	}

	/// A straight stroke gets an arrow, because a plain line doesn't show its direction.
	private static func withArrow(_ points: [CGPoint]) -> [CGPoint] {
		guard let start = points.first, let end = points.last else { return points }

		let (dx, dy) = (end.x - start.x, end.y - start.y)
		let length = zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
		guard length > 0, hypot(dx, dy) > 0.95 * length else { return points }

		let wing = 0.3
		return points + [CGPoint(x: end.x - wing * (dx - dy), y: end.y - wing * (dy + dx)), end, CGPoint(x: end.x - wing * (dx + dy), y: end.y - wing * (dy - dx))]
	}
}

extension ActivationKey {
	/// Short enough for a tile, such as "Right ⌘ key".
	var name: String {
		guard keys.count == 1, let key = keys.first else { return "\(keys.count) keys" }
		if key.kind == .fn { return "fn key" }
		return key.side == .either ? "\(key.kind.title) key" : "\(key.side.title) \(key.kind.symbol) key"
	}
}

extension IndicatorMode {
	var name: String {
		switch self {
		case .indicator: "Small"
		case .wholePad: "Whole pad"
		case .none: "Nothing"
		}
	}
}

/// The stops of the vibration sliders in words.
enum VibrationNames {
	static func strength(_ value: Int) -> String { ["Lightest", "Light", "Medium", "Strong", "Strongest"][value - Config.hapticRange.lowerBound] }

	static func bumps(_ value: Int) -> String { ["Fewest", "Fewer", "Medium", "More", "Most"][value - Config.hapticRange.lowerBound] }
}
