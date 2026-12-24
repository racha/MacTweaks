import MacTweaksCore
import SwiftUI

struct ButtonsEditor: View {
	@Binding var layout: Layout
	@Binding var selection: PadButton.ID?

	var body: some View {
		VStack(spacing: 0) {
			PartHeader(title: title, switchTitle: layout.buttonsEnabled ? "Top buttons" : nil, isOn: Binding(get: { layout.buttonsEnabled }, set: setOn)) {
				if layout.buttonsEnabled { actions }
			}

			Form {
				if let selected, layout.buttonsEnabled {
					ButtonFields(button: $layout.buttons.element(selected), showsWidth: showsWidth).id(selected.id)
				} else {
					Text("The top of the trackpad works as usual.").foregroundStyle(.secondary)
				}
			}
			.formStyle(.grouped)
		}
	}

	/// The first button stands in until one is chosen, and after a template has replaced them all.
	private var index: Int { layout.buttons.firstIndex { $0.id == selection } ?? 0 }

	private var selected: PadButton? { layout.buttons.indices.contains(index) ? layout.buttons[index] : nil }

	private var title: String { layout.buttonsEnabled ? "Button \(index + 1) of \(layout.buttons.count)" : "Top buttons" }

	/// A single button always fills the row.
	private var showsWidth: Bool { (2...PadGeometry.maxWeightedButtons).contains(layout.buttons.count) }

	private var actions: some View {
		HStack(spacing: 2) {
			IconButton(title: "Move left", symbol: "arrow.left") { move(by: -1) }
				.keyboardShortcut(.leftArrow, modifiers: [.command, .option])
				.disabled(index == 0)
			IconButton(title: "Move right", symbol: "arrow.right") { move(by: 1) }
				.keyboardShortcut(.rightArrow, modifiers: [.command, .option])
				.disabled(index >= layout.buttons.count - 1)
			IconButton(title: "Add button", symbol: "plus", action: add).disabled(layout.buttons.count >= Layout.maxButtons)
			IconButton(title: "Delete button", symbol: "trash", action: remove).disabled(layout.buttons.count <= 1)
		}
	}

	private func setOn(_ isOn: Bool) {
		if isOn, layout.buttons.isEmpty { add() }
		layout.buttonsEnabled = isOn
	}

	private func add() {
		let button = PadButton(title: "New button")
		layout.buttons.append(button)
		selection = button.id
	}

	private func remove() {
		guard layout.buttons.count > 1 else { return }

		var buttons = layout.buttons
		buttons.remove(at: index)
		let neighbor = buttons[min(index, buttons.count - 1)].id
		layout.buttons = buttons
		selection = neighbor
	}

	private func move(by offset: Int) {
		let (from, to) = (index, index + offset)
		guard layout.buttons.indices.contains(to) else { return }

		selection = layout.buttons[from].id
		layout.buttons.swapAt(from, to)
	}
}

struct IconButton: View {
	let title: String
	let symbol: String
	let action: () -> Void

	var body: some View {
		Button(action: action) { Image(systemName: symbol).frame(width: 18, height: 18).contentShape(.rect) }
			.buttonStyle(.borderless)
			.accessibilityLabel(title)
			.help(title)
	}
}

private struct ButtonFields: View {
	private static let widthStep = 0.25

	@Binding var button: PadButton
	let showsWidth: Bool

	var body: some View {
		TextField("Title", text: $button.title)

		SymbolPicker(symbol: $button.symbol)

		ActionPicker(title: "Action", action: Binding(get: { button.action }, set: setAction))

		if showsWidth { Slider(value: $button.weight, in: PadButton.weightRange, step: Self.widthStep) { Text("Width") } }
	}

	/// The title and symbol follow the action until the person changes the title.
	private func setAction(_ action: PadAction) {
		let (old, new) = (ActionCatalog.info(button.action), ActionCatalog.info(action))
		if ["", "New button", old.title].contains(button.title) { (button.title, button.symbol) = (new.title, new.symbol) }
		button.action = action
	}
}

private struct SymbolPicker: View {
	private static let columns = Array(repeating: GridItem(.fixed(32), spacing: 4), count: 8)
	private static let extraSymbols = [
		"circle", "star.fill", "heart.fill", "flag.fill", "bookmark.fill", "tag.fill", "bell.fill", "bolt.fill", "wand.and.stars", "paintbrush.fill",
		"pencil", "eraser.fill", "textformat", "bold", "italic", "list.bullet", "checkmark", "trash.fill", "paperplane.fill", "envelope.fill",
		"message.fill", "phone.fill", "video.fill", "mic.fill", "mic.slash.fill", "calendar", "clock.fill", "timer", "map.fill", "house.fill",
		"person.fill", "photo.fill", "film", "music.note", "play.fill", "pause.fill", "stop.fill", "record.circle", "gobackward.10", "goforward.10",
		"terminal.fill", "hammer.fill", "ladybug.fill", "globe", "square.and.arrow.up", "square.and.arrow.down", "sidebar.left", "gearshape.fill",
	]
	private static let symbols = ActionCatalog.actions.map { ActionCatalog.info($0).symbol } + extraSymbols

	@Binding var symbol: String

	@State private var isOpen = false

	var body: some View {
		LabeledContent("Symbol") {
			Button { isOpen = true } label: { Image(systemName: symbol).frame(width: 24, height: 18) }
				.accessibilityLabel("Choose symbol, \(spoken(symbol))")
				.popover(isPresented: $isOpen) { grid }
		}
	}

	private var grid: some View {
		ScrollView {
			LazyVGrid(columns: Self.columns, spacing: 4) {
				ForEach(Self.symbols, id: \.self) { name in
					Button { choose(name) } label: { Image(systemName: name).font(.title3).frame(width: 32, height: 32).contentShape(.rect) }
						.buttonStyle(.plain)
						.background(name == symbol ? AnyShapeStyle(.selection) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 6))
						.accessibilityLabel(spoken(name))
						.accessibilityAddTraits(name == symbol ? .isSelected : [])
				}
			}
			.padding(12)
		}
		.frame(height: 300)
	}

	private func choose(_ name: String) {
		symbol = name
		isOpen = false
	}

	private func spoken(_ name: String) -> String { name.replacingOccurrences(of: ".", with: " ") }
}
