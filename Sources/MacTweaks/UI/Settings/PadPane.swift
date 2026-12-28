import MacTweaksCore
import SwiftUI

/// What the inspector shows: a part of the chosen layout, or a setting for all of them.
enum PadPart: Hashable {
	case buttons, edge(PadEdge), shapes
	case hold, vibration, screen

	init?(_ zone: PadZone) {
		switch zone {
		case .button: self = .buttons
		case .slider(let edge): self = .edge(edge)
		case .draw: self = .shapes
		case .passthrough: return nil
		}
	}
}

struct PadSelection {
	/// Nil, or the id of a layout that is gone, means Everything.
	var layoutID: Layout.ID?
	var part = PadPart.edge(.right)
	/// The first button stands in until one is chosen, and after a template has replaced them all.
	var buttonID: PadButton.ID?
	/// Brings the old choice back when an edge is switched off and on again.
	var lastActions: [Layout.ID: [PadEdge: SliderAction]] = [:]
	/// The place whose action list the inspector starts with.
	var openSlot: ActionSlot?

	func buttonIndex(in layout: Layout) -> Int { layout.buttons.firstIndex { $0.id == buttonID } ?? 0 }
}

struct PadPane: View {
	private static let columnPadding = EdgeInsets(top: 14, leading: 24, bottom: 24, trailing: 18)
	private static let tileGap = 16.0
	/// Wider than this it no longer looks like a trackpad with its settings beside it.
	private static let widestPad = 1.35

	@Bindable var model: AppModel
	@Binding var selection: PadSelection

	@State private var showsTemplates = false
	@Environment(\.allowAccessibility) private var allowAccessibility

	private var layout: Layout { model.config.layouts.first { $0.id == selection.layoutID } ?? model.config.layouts[0] }

	var body: some View {
		VStack(spacing: 0) {
			topRow

			problem

			HStack(spacing: 0) {
				padColumn

				PadInspector(model: model, layout: binding(for: layout), selection: $selection, openSlot: selection.openSlot)
					// What was open belongs to the old part.
					.id(InspectedPart(layout: layout.id, part: selection.part, button: selection.part == .buttons ? selection.buttonID : nil))
					.padding(EdgeInsets(top: 14, leading: 0, bottom: 24, trailing: 20))
			}
			.opacity(model.config.enabled ? 1 : 0.4)
		}
		.sheet(isPresented: $showsTemplates) { TemplateSheet(model: model, target: layout) { choose($0) } }
	}

	private struct InspectedPart: Hashable {
		let layout: Layout.ID
		let part: PadPart
		let button: PadButton.ID?
	}

	private var topRow: some View {
		TopRow {
			LayoutChips(layouts: model.config.layouts, chosen: layout.id, choose: choose, delete: delete).layoutPriority(1)

			Menu {
				Button("Choose app…", action: addApp)
				Button("From template…") { showsTemplates = true }
				Divider()
				Button("Import…") { if let id = Dialogs.importLayout(into: model) { choose(id) } }
			} label: {
				IconLabel(symbol: "plus")
			}
			.iconMenu("Add a layout for an app")

			Spacer(minLength: 24)

			Menu {
				Button("Use a template…") { showsTemplates = true }
				Button("Export…") { Dialogs.export(layout) }

				if layout.bundleID != nil {
					Divider()
					Button("Delete layout…", role: .destructive) { delete(layout) }
				}
			} label: {
				IconLabel(symbol: "ellipsis")
			}
			.iconMenu("More for this layout")

			Toggle("Use Pad", isOn: $model.config.enabled).toggleStyle(SettingsSwitchStyle()).help("Turn the pad on or off everywhere").padding(.leading, 12)
		}
	}

	/// What keeps the pad from working.
	@ViewBuilder
	private var problem: some View {
		if !model.multitouchAvailable {
			Banner(title: "This macOS version isn't supported", message: "MacTweaks can't read the trackpad here.") {}
		} else if model.needsMoving {
			MoveBanner()
		} else if !model.accessibilityGranted {
			Banner(title: "MacTweaks needs Accessibility", message: "Allow it in Privacy & Security. The pad starts working right away.") {
				Button("Allow Accessibility…", action: allowAccessibility)
			}
		} else if !model.trackpadFound {
			Banner(title: "No trackpad found", message: "Connect a trackpad to use the pad.") {}
		}
	}

	private var padColumn: some View {
		GeometryReader { proxy in
			let size = proxy.size
			let padHeight = max(size.height - PadTiles.height - Self.tileGap, 0)
			VStack(spacing: Self.tileGap) {
				PadView(layout: layout, selection: $selection)

				PadTiles(config: model.config, part: $selection.part)
			}
			.frame(width: min(size.width, padHeight * Self.widestPad), height: size.height)
			.frame(width: size.width)
		}
		.padding(Self.columnPadding)
	}

	private func binding(for layout: Layout) -> Binding<Layout> {
		Binding { model.config.layouts.first { $0.id == layout.id } ?? layout } set: { model.updateLayout($0) }
	}

	private func choose(_ id: Layout.ID) { selection.layoutID = id }

	private func addApp() {
		guard let url = Dialogs.chooseApp(), let bundleID = Bundle(url: url)?.bundleIdentifier else { return }
		if let existing = model.layout(forBundleID: bundleID) { return choose(existing.id) }

		var layout = Layout(name: AppInfo.name(at: url), bundleID: bundleID)
		layout.copyParts(from: model.config.layouts[0])
		model.addLayout(layout)
		choose(layout.id)
	}

	private func delete(_ layout: Layout) {
		guard Dialogs.confirm("Delete the \(layout.name) layout?", "That app will use the Everything layout. This can't be undone.", button: "Delete") else { return }

		model.removeLayout(id: layout.id)
	}
}

private extension View {
	func iconMenu(_ title: String) -> some View {
		menuStyle(.button).buttonStyle(RowStyle()).menuIndicator(.hidden).fixedSize().accessibilityLabel(title).help(title)
	}
}
