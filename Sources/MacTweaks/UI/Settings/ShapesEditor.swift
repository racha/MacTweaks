import MacTweaksCore
import SwiftUI

struct ShapeSettings<ActionField: View>: View {
	let model: AppModel
	@Binding var layout: Layout
	/// Opens the action list for a shape.
	@ViewBuilder let actionField: (ActionSlot) -> ActionField

	@State private var isTeaching = false
	@Environment(\.settingsColors) private var colors

	/// A shape that was only renamed is still the same one.
	private var missing: [Shape] { BuiltInShapes.all.filter { ready in !layout.shapes.contains { $0.name == ready.name || $0.samples == ready.samples } } }

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			ForEach(layout.shapes) { row($layout.shapes.element($0)) }

			Button("Draw your own shape…") { isTeaching = true }.buttonStyle(AccentStyle(height: 38, radius: 11, isWide: true))

			if !missing.isEmpty {
				FieldLabel(title: "Ready-made shapes").padding(.top, 8).padding(.horizontal, 6).padding(.bottom, -2)

				LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
					ForEach(missing, id: \.name) { shape in ReadyShape(shape: shape) { add(Shape(name: shape.name, action: shape.action, samples: shape.samples)) } }
				}
			}
		}
		.padding(.top, 12)
		.padding(.horizontal, 4)
		.onChange(of: isTeaching) { model.taughtLayoutID = isTeaching ? layout.id : nil }
		.onDisappear { if isTeaching { model.taughtLayoutID = nil } }
		.sheet(isPresented: $isTeaching) { TeachShapeSheet(model: model, shapes: layout.shapes, save: add) }
	}

	private func row(_ shape: Binding<Shape>) -> some View {
		let (id, name) = (shape.wrappedValue.id, shape.wrappedValue.name)
		return HStack(alignment: .top, spacing: 4) {
			actionField(.shape(id))
				.overlay(alignment: .topLeading) {
					HStack(spacing: 11) {
						ShapeThumbnail(points: shape.wrappedValue.samples.first ?? [], side: 26).padding(.vertical, 9).allowsHitTesting(false)

						// Above the action, which is the rest of the row.
						ShapeNameField(name: shape.name).frame(height: 19).padding(.top, 4).frame(maxHeight: .infinity, alignment: .top)
					}
					.frame(height: ShapeActionLabel.height)
					.padding(.leading, 8)
				}

			Button { layout.shapes.removeAll { $0.id == id } } label: {
				Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(colors.secondary).frame(width: 28, height: 28).contentShape(.rect)
			}
			.buttonStyle(RowStyle())
			.accessibilityLabel("Remove \(name)")
			.help("Remove \(name)")
			.frame(height: ShapeActionLabel.height)
		}
		.padding(4)
		.background(colors.field, in: .rect(cornerRadius: 12))
		.overlay {
			ZStack {
				RoundedRectangle(cornerRadius: 12).strokeBorder(colors.line)
				RoundedRectangle(cornerRadius: 12).strokeBorder(colors.outline)
			}
			.allowsHitTesting(false)
		}
	}

	private func add(_ shape: Shape) { layout.shapes.append(shape) }
}

private struct ShapeNameField: View {
	@Binding var name: String

	var body: some View { TextField("Name", text: $name, prompt: Text("Name")).textFieldStyle(.plain).font(.system(size: 13, weight: .semibold)).accessibilityLabel("Name of the shape") }
}

/// The row of a shape without its thumbnail and name, which lie above.
struct ShapeActionLabel: View {
	static let height = 44.0

	let action: PadAction

	@Environment(\.settingsColors) private var colors

	var body: some View {
		Text(ActionCatalog.label(action))
			.text(12)
			.foregroundStyle(colors.secondary)
			.lineLimit(1)
			.padding(.leading, 45)
			.padding(.trailing, 8)
			.padding(.bottom, 4)
			.frame(maxWidth: .infinity, minHeight: Self.height, maxHeight: Self.height, alignment: .bottomLeading)
	}
}

private struct ReadyShape: View {
	let shape: Shape
	let add: () -> Void

	@Environment(\.settingsColors) private var colors

	var body: some View {
		let label = "Add \(shape.name), \(ActionCatalog.info(shape.action).title)"
		Button(action: add) {
			ShapeThumbnail(points: shape.samples.first ?? [], side: 24, weight: 1.7, tint: colors.symbol)
				.frame(maxWidth: .infinity, minHeight: 46)
				.background(colors.field, in: .rect(cornerRadius: 11))
				.overlay {
					ZStack {
						RoundedRectangle(cornerRadius: 11).strokeBorder(colors.line)
						RoundedRectangle(cornerRadius: 11).strokeBorder(colors.outline)
					}
				}
				.contentShape(.rect(cornerRadius: 11))
				.contentShape(.focusEffect, .rect(cornerRadius: 11))
		}
		.buttonStyle(LiftStyle())
		.accessibilityLabel(label)
		.help(label)
	}
}
