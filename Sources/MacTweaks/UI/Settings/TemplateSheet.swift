import MacTweaksCore
import SwiftUI

struct TemplateSheet: View {
	let model: AppModel
	/// The layout an everyday template replaces.
	let target: Layout
	var templates = Templates.all
	let open: (Layout.ID) -> Void

	@State var selection: PadTemplate.ID?
	@State private var search = ""
	@Environment(\.dismiss) private var dismiss

	var body: some View {
		VStack(spacing: 0) {
			HStack {
				Text("Templates").font(.title2.weight(.semibold))
				Spacer()
				TextField("Search", text: $search).textFieldStyle(.roundedBorder).frame(width: 180)
			}
			.padding(16)

			Divider()

			HStack(spacing: 0) {
				list.frame(width: 220)

				Divider()

				preview.frame(maxWidth: .infinity, maxHeight: .infinity)
			}

			Divider()

			HStack {
				Spacer()
				Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
				Button("Use template", action: use).keyboardShortcut(.defaultAction).disabled(selected == nil)
			}
			.padding(16)
		}
		.frame(width: 680, height: 500)
		.sheetTheme()
	}

	private var selected: PadTemplate? { templates.first { $0.id == selection } }

	private var matches: [PadTemplate] { search.isEmpty ? templates : templates.filter { $0.name.localizedCaseInsensitiveContains(search) } }

	private var list: some View {
		List(selection: $selection) {
			section("Apps", matches.filter(\.isApp))

			section("Everyday", matches.filter { !$0.isApp })
		}
		.overlay { if matches.isEmpty { Text("No templates found").foregroundStyle(.secondary) } }
	}

	@ViewBuilder
	private func section(_ title: String, _ templates: [PadTemplate]) -> some View {
		if !templates.isEmpty { Section(title) { ForEach(templates) { LayoutLabel(layout: $0.layout, title: $0.name).tag($0.id) } } }
	}

	@ViewBuilder
	private var preview: some View {
		if let selected {
			let layout = selected.layout
			VStack(spacing: 14) {
				PadDiagram(layout: layout).frame(height: 230)

				if !layout.shapes.isEmpty {
					VStack(alignment: .leading, spacing: 4) {
						ForEach(layout.shapes) { shape in
							HStack {
								ShapeThumbnail(points: shape.samples.first ?? [])
								Text("\(shape.name) → \(ActionCatalog.label(shape.action))").lineLimit(1)
							}
						}
					}
				}

				Text(effect(of: selected)).foregroundStyle(.secondary)
			}
			.padding(20)
		} else {
			Text("Choose a template to see it here.").foregroundStyle(.secondary)
		}
	}

	private func effect(of template: PadTemplate) -> String {
		guard template.isApp else { return "Replaces the buttons, sliders and shapes in \(target.name)." }
		return model.layout(forBundleID: template.layout.bundleID) == nil ? "Adds a layout for \(template.name)." : "Replaces your layout for \(template.name)."
	}

	private func use() {
		guard let selected else { return }

		let id = selected.isApp ? addApp(selected) : replaceTarget(with: selected)
		guard let id else { return }

		open(id)
		dismiss()
	}

	private func addApp(_ template: PadTemplate) -> Layout.ID? {
		var layout = Layout(name: template.layout.name, bundleID: template.layout.bundleID)
		layout.copyParts(from: template.layout)
		return Dialogs.add(layout, to: model)
	}

	private func replaceTarget(with template: PadTemplate) -> Layout.ID? {
		let message = "Its buttons, sliders and shapes will be replaced with the \(template.name) template. This can't be undone."
		guard Dialogs.confirm("Replace the \(target.name) layout?", message, button: "Replace") else { return nil }

		var layout = target
		layout.copyParts(from: template.layout)
		model.updateLayout(layout)
		return layout.id
	}
}
