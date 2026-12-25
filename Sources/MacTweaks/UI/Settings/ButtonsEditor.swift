import MacTweaksCore
import SwiftUI

/// Moves, adds and deletes buttons.
struct ButtonActions: View {
	@Binding var layout: Layout
	let index: Int
	let choose: (PadButton.ID) -> Void
	let add: () -> Void

	var body: some View {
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

	private func remove() {
		guard layout.buttons.count > 1 else { return }

		var buttons = layout.buttons
		buttons.remove(at: index)
		layout.buttons = buttons
		choose(buttons[min(index, buttons.count - 1)].id)
	}

	private func move(by offset: Int) {
		guard layout.buttons.indices.contains(index + offset) else { return }

		choose(layout.buttons[index].id)
		layout.buttons.swapAt(index, index + offset)
	}
}

struct ButtonFields: View {
	private static let widthStep = 0.25

	@Binding var button: PadButton
	/// A single button always fills the row, and many are equally wide.
	let showsWidth: Bool

	var body: some View {
		LabeledContent("Title") { TextField("Title", text: $button.title).settingsField() }

		LabeledContent("Symbol") { SymbolPicker(symbol: $button.symbol) }

		if showsWidth {
			LabeledContent("Width") {
				SettingsSlider(title: "Width", spoken: "\(button.weight.formatted()) times", range: PadButton.weightRange, step: Self.widthStep, value: $button.weight)
			}
		}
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
		Button { isOpen = true } label: {
			HStack(spacing: 10) {
				RowSymbol(name: symbol)
				Text("Change…").text()
			}
			.fieldBox()
		}
		.buttonStyle(RowStyle(radius: 9))
		.accessibilityLabel("Change symbol, \(spoken(symbol))")
		.popover(isPresented: $isOpen) { grid }
	}

	private var grid: some View {
		ScrollView {
			LazyVGrid(columns: Self.columns, spacing: 4) {
				ForEach(Self.symbols, id: \.self) { name in
					Button { choose(name) } label: { Image(systemName: name).font(.title3).frame(width: 32, height: 32).contentShape(.rect) }
						.buttonStyle(RowStyle(radius: 6, fill: name == symbol ? SettingsColors.accent : .clear))
						.foregroundStyle(name == symbol ? AnyShapeStyle(SettingsColors.onTint) : AnyShapeStyle(.primary))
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
