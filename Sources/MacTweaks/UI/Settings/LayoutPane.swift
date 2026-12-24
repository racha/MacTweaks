import MacTweaksCore
import SwiftUI

enum PadPart: Hashable {
	case buttons, left, right, bottom, draw

	init?(_ zone: PadZone) {
		switch zone {
		case .button: self = .buttons
		case .slider(.left): self = .left
		case .slider(.right): self = .right
		case .slider(.bottom): self = .bottom
		case .draw: self = .draw
		case .passthrough: return nil
		}
	}
}

struct LayoutPane: View {
	private static let padHeight = 170.0...260.0
	private static let padMargin = 10.0

	let model: AppModel
	@Binding var layout: Layout
	@State var part = PadPart.buttons

	@State private var buttonID: PadButton.ID?

	var body: some View {
		VStack(spacing: 0) {
			pad

			editor.frame(maxHeight: .infinity)
		}
		.navigationTitle(layout.name)
	}

	private var pad: some View {
		let surface = RoundedRectangle(cornerRadius: PadDiagram.cornerRadius + Self.padMargin)
		return PadDiagram(layout: layout, selection: selectedZone, onSelect: select)
			.frame(minHeight: Self.padHeight.lowerBound, maxHeight: Self.padHeight.upperBound)
			.padding(Self.padMargin)
			.background(.quaternary.opacity(0.5), in: surface)
			.contentShape(.focusEffect, surface)
			.accessibilityElement(children: .contain)
			.accessibilityLabel("Pad")
			// Arrow keys choose a part even when macOS doesn't let Tab reach buttons.
			.focusable(interactions: .edit)
			.onMoveCommand { if let next = neighbor(of: selectedZone, $0) { select(next) } }
			.padding(.top, 8)
			.padding(.horizontal, 20)
	}

	@ViewBuilder
	private var editor: some View {
		switch part {
		case .buttons: ButtonsEditor(layout: $layout, selection: $buttonID)
		case .left: SliderEditor(edge: .left, action: $layout.left).id(part)
		case .right: SliderEditor(edge: .right, action: $layout.right).id(part)
		case .bottom: SliderEditor(edge: .bottom, action: $layout.bottom).id(part)
		case .draw: ShapesEditor(model: model, layout: $layout)
		}
	}

	private var selectedZone: PadZone {
		switch part {
		case .buttons: .button(layout.buttonsEnabled ? layout.buttons.firstIndex { $0.id == buttonID } ?? 0 : 0)
		case .left: .slider(.left)
		case .right: .slider(.right)
		case .bottom: .slider(.bottom)
		case .draw: .draw
		}
	}

	private func select(_ zone: PadZone) {
		if let next = PadPart(zone) { part = next }
		if case .button(let index) = zone, layout.buttons.indices.contains(index) { buttonID = layout.buttons[index].id }
	}

	/// The closest part that lies completely on that side.
	private func neighbor(of zone: PadZone, _ direction: MoveCommandDirection) -> PadZone? {
		let from = PadDiagram.area(of: zone, in: layout)
		let buttons = layout.buttonsEnabled ? layout.buttons.indices.map(PadZone.button) : [.button(0)]
		let zones = buttons + [.slider(.left), .draw, .slider(.right), .slider(.bottom)]
		let distances = zones.compactMap { zone -> (zone: PadZone, distance: Double)? in
			let area = PadDiagram.area(of: zone, in: layout)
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
}

/// Names the chosen part above its settings and switches it on and off.
struct PartHeader<Actions: View>: View {
	let title: String
	/// Shown beside the switch when it covers something else than the title says.
	var switchTitle: String?
	@Binding var isOn: Bool
	@ViewBuilder let actions: Actions

	var body: some View {
		HStack(spacing: 10) {
			Text(title).font(.title3.weight(.semibold)).foregroundStyle(.primary).accessibilityAddTraits(.isHeader)

			actions

			Spacer()

			if let switchTitle { Text(switchTitle).font(.callout).foregroundStyle(.secondary).accessibilityHidden(true) }
			Toggle(switchTitle ?? title, isOn: $isOn).toggleStyle(.switch).controlSize(.small).labelsHidden()
		}
		.frame(minHeight: 24)
		.padding(.horizontal, 30)
		.padding(.top, 20)
	}
}

extension Text {
	/// Section footers in a grouped form are trailing by default.
	func footnoteStyle() -> some View { foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
}

extension Binding {
	/// One element by id. Keeps returning the last known element while a view of a deleted one goes away.
	func element<Element: Identifiable>(_ element: Element) -> Binding<Element> where Value == [Element] {
		Binding<Element> { wrappedValue.first { $0.id == element.id } ?? element } set: { newValue in
			guard let index = wrappedValue.firstIndex(where: { $0.id == element.id }) else { return }
			wrappedValue[index] = newValue
		}
	}
}
