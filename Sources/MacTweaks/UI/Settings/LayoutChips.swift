import MacTweaksCore
import SwiftUI

/// Every layout, Everything first. They scroll when there are more than fit.
struct LayoutChips: View {
	/// With more, only the chosen one shows its name.
	private static let maxNamed = 4

	let layouts: [Layout]
	let chosen: Layout.ID
	let choose: (Layout.ID) -> Void
	let delete: (Layout) -> Void

	@FocusState private var focused: Layout.ID?

	var body: some View {
		ViewThatFits(in: .horizontal) {
			chips

			ScrollViewReader { scroller in
				ScrollView(.horizontal) { chips }
					.scrollIndicators(.never)
					.onAppear { scroller.scrollTo(chosen) }
					.onChange(of: chosen) { scroller.scrollTo(chosen) }
			}
		}
		.accessibilityElement(children: .contain)
		.accessibilityLabel("Layouts")
		.onMoveCommand(perform: move)
	}

	private var chips: some View {
		HStack(spacing: 4) {
			ForEach(layouts) { layout in
				LayoutChip(
					layout: layout, isChosen: layout.id == chosen, showsName: layout.id == chosen || layouts.count <= Self.maxNamed,
					choose: { choose(layout.id) }, delete: layout.bundleID == nil ? nil : { delete(layout) }
				)
				.focused($focused, equals: layout.id)
				.id(layout.id)
			}
		}
		.frame(height: SettingsView.topRowHeight)
	}

	private func move(_ direction: MoveCommandDirection) {
		guard let index = layouts.firstIndex(where: { $0.id == focused }) else { return }

		if direction == .left, index > 0 { focused = layouts[index - 1].id }
		if direction == .right, index < layouts.count - 1 { focused = layouts[index + 1].id }
	}
}

private struct LayoutChip: View {
	private static let longestName = 160.0

	let layout: Layout
	let isChosen: Bool
	let showsName: Bool
	let choose: () -> Void
	/// Nil for Everything, which always stays.
	let delete: (() -> Void)?

	@Environment(\.settingsColors) private var colors

	var body: some View {
		Button(action: choose) {
			HStack(spacing: 7) {
				LayoutIcon(bundleID: layout.bundleID)

				if showsName { Text(layout.name).text(13, isChosen ? .semibold : .regular).lineLimit(1).frame(maxWidth: Self.longestName).fixedSize(horizontal: true, vertical: false) }
			}
			.padding(.leading, 5)
			.padding(.trailing, showsName ? 11 : 5)
			.frame(height: 30)
		}
		.buttonStyle(RowStyle(radius: 9, fill: isChosen ? colors.chosenRow : .clear))
		// Replaced by the focus below, which Tab reaches even when macOS keeps it from buttons.
		.focusable(false)
		.keyboardFocus(radius: 9)
		.onKeyPress(keys: [.return, .space]) { _ in
			choose()
			return .handled
		}
		.onDeleteCommand(perform: delete)
		.accessibilityLabel(layout.name)
		.accessibilityAddTraits(isChosen ? .isSelected : [])
		.help(layout.name)
		.contextMenu {
			Button("Export…") { Dialogs.export(layout) }
			if let delete { Button("Delete…", action: delete) }
		}
	}
}
