import MacTweaksCore
import SwiftUI

struct ShapesEditor: View {
	let model: AppModel
	@Binding var layout: Layout

	@State private var isTeaching = false

	var body: some View {
		VStack(spacing: 0) {
			PartHeader(title: "Shapes", switchTitle: "Drawing", isOn: $layout.drawEnabled) {}

			Form {
				if !layout.drawEnabled {
					Text("The middle of the trackpad works as usual.").foregroundStyle(.secondary)
				} else {
					if layout.shapes.isEmpty { Text("No shapes yet.").foregroundStyle(.secondary) }

					ForEach(layout.shapes) { card($layout.shapes.element($0)) }

					Section {} footer: { addMenu.frame(maxWidth: .infinity, alignment: .leading) }
				}
			}
			.formStyle(.grouped)
		}
		.onChange(of: isTeaching) { model.taughtLayoutID = isTeaching ? layout.id : nil }
		.sheet(isPresented: $isTeaching) { TeachShapeSheet(model: model, shapes: layout.shapes, save: add) }
	}

	private func card(_ shape: Binding<Shape>) -> some View {
		let (id, name) = (shape.wrappedValue.id, shape.wrappedValue.name)
		return Section {
			HStack(spacing: 10) {
				ShapeThumbnail(points: shape.wrappedValue.samples.first ?? [], side: 26)

				TextField("Name", text: shape.name, prompt: Text("Name")).labelsHidden().multilineTextAlignment(.leading)

				IconButton(title: "Delete \(name)", symbol: "trash") { layout.shapes.removeAll { $0.id == id } }
			}

			ActionPicker(title: "Action", action: shape.action)
		}
	}

	private var addMenu: some View {
		Menu {
			Button("Teach a shape…") { isTeaching = true }

			Section("Built-in") {
				ForEach(BuiltInShapes.all) { shape in Button(shape.name) { add(Shape(name: shape.name, action: shape.action, samples: shape.samples)) } }
			}
		} label: {
			Label("Add shape", systemImage: "plus")
		}
		.fixedSize()
	}

	private func add(_ shape: Shape) { layout.shapes.append(shape) }
}

struct ShapeThumbnail: View {
	let points: [CGPoint]
	var side = 20.0

	var body: some View {
		StrokeTrail(points: points)
			.stroke(.tint, style: StrokeStyle(lineWidth: max(side / 12, 1.5), lineCap: .round, lineJoin: .round))
			.padding(side / 8)
			.frame(width: side, height: side)
			.accessibilityHidden(true)
	}
}
