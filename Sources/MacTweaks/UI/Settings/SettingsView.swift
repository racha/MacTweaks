import MacTweaksCore
import SwiftUI

enum SettingsPage: Hashable { case general, pad, layout(Layout.ID), bar }

struct SettingsView: View {
	nonisolated static let defaultSize = CGSize(width: 820, height: 720)
	nonisolated static let minimumSize = CGSize(width: 700, height: 560)
	private static let sidebarWidth = 208.0

	@Bindable var model: AppModel
	@State var page = SettingsPage.general
	var part = PadPart.buttons

	@State private var showsTemplates = false

	var body: some View {
		columns
			.background { if !isFlat { WindowBlur().ignoresSafeArea() } }
			.environment(\.appStyle, model.config.style)
			.frame(minWidth: Self.minimumSize.width, minHeight: Self.minimumSize.height)
			.sheet(isPresented: $showsTemplates) { TemplateSheet(model: model, target: selectedLayout ?? model.config.layouts[0]) { page = .layout($0) } }
			// An import or a template can remove the page from under the selection.
			.onChange(of: model.config.layouts.map(\.id)) { if case .layout = page, selectedLayout == nil { page = .pad } }
			.onChange(of: model.requestedPage, initial: true) {
				guard let requested = model.requestedPage else { return }

				page = requested
				model.requestedPage = nil
			}
	}

	/// macOS 26 always floats the sidebar of a split view above the window, so there the same two parts simply sit side by side.
	@ViewBuilder
	private var columns: some View {
		if #available(macOS 26, *) {
			HStack(spacing: 0) {
				sidebarColumn.scrollEdgeEffectHidden().frame(width: Self.sidebarWidth)

				detail.overlay(alignment: .topLeading) { titleBarTitle }.frame(maxWidth: .infinity, maxHeight: .infinity)
			}
			.toolbar(removing: .title)
			.toolbar { toolbar }
		} else {
			NavigationSplitView(columnVisibility: .constant(.all)) {
				sidebarColumn
					.toolbar(removing: .sidebarToggle)
					.navigationSplitViewColumnWidth(min: 190, ideal: Self.sidebarWidth, max: 280)
			} detail: {
				detail.toolbar { toolbar }
			}
		}
	}

	private var isFlat: Bool { model.config.style == .flat }

	private var sidebarColumn: some View {
		sidebar
			.safeAreaInset(edge: .bottom, spacing: 0) { addMenu }
			.scrollContentBackground(.hidden)
			.background(isFlat ? Color(nsColor: .quaternarySystemFill) : .black.opacity(0.1))
			.background(isFlat ? Color(nsColor: .windowBackgroundColor) : .clear)
	}

	/// Without a split view the window's own title would sit above the sidebar, so this one takes its usual place in the title bar.
	private var titleBarTitle: some View {
		GeometryReader { proxy in
			let height = proxy.safeAreaInsets.top
			Text(title).font(.title3.weight(.semibold)).lineLimit(1).frame(height: height).padding(.leading, 20).offset(y: -height)
		}
		.allowsHitTesting(false)
	}

	private var title: String {
		switch page {
		case .general: "General"
		case .pad, .layout: selectedLayout?.name ?? "Pad"
		case .bar: "Bar"
		}
	}

	private var selectedLayout: Layout? {
		guard case .layout(let id) = page else { return nil }
		return model.config.layouts.first { $0.id == id }
	}

	private var sidebar: some View {
		let layouts = model.config.layouts
		return List(selection: Binding(get: { page }, set: { if let next = $0 { page = next } })) {
			Label("General", systemImage: "gearshape").tag(SettingsPage.general).listRowSeparator(.hidden)

			Section {
				Label("Pad", systemImage: "hand.draw").tag(SettingsPage.pad).listRowSeparator(.hidden)

				ForEach(layouts) { layout in
					LayoutLabel(layout: layout)
						.tag(SettingsPage.layout(layout.id))
						.listRowSeparator(.hidden)
						.contextMenu {
							Button("Export…") { Dialogs.export(layout) }
							if layout.bundleID != nil { Button("Delete…") { delete(layout) } }
						}
				}
			} header: {
				Text("Pad").listRowSeparator(.hidden)
			}
			.listSectionSeparator(.hidden)

			Section {
				Label("Bar", systemImage: "dock.rectangle").tag(SettingsPage.bar).listRowSeparator(.hidden)
			} header: {
				Text("Bar").listRowSeparator(.hidden)
			}
			.listSectionSeparator(.hidden)
		}
		.onDeleteCommand { if let selectedLayout, selectedLayout.bundleID != nil { delete(selectedLayout) } }
	}

	private var addMenu: some View {
		Menu {
			Button("Choose app…", action: addApp)
			Button("From template…") { showsTemplates = true }
			Divider()
			Button("Import…") { if let id = Dialogs.importLayout(into: model) { page = .layout(id) } }
		} label: {
			HStack(spacing: 8) {
				Image(systemName: "plus").frame(width: 18)
				Text("Add layout")
			}
			.foregroundStyle(.secondary)
		}
		.menuStyle(.button)
		.buttonStyle(.plain)
		.menuIndicator(.hidden)
		.fixedSize()
		.help("Add a layout for an app")
		.frame(maxWidth: .infinity, alignment: .leading)
		.padding(.horizontal, 20)
		.padding(.vertical, 14)
	}

	/// Never empty, because a title bar without items is shorter and moves the window buttons. General keeps the switch's space without showing it.
	@ToolbarContentBuilder
	private var toolbar: some ToolbarContent {
		// Items start at the left when the window shows no title.
		if #available(macOS 26, *) { ToolbarSpacer(.flexible, placement: .primaryAction) }

		if let selectedLayout {
			if #available(macOS 26, *) {
				ToolbarItem(placement: .primaryAction) { moreMenu(for: selectedLayout) }.sharedBackgroundVisibility(.hidden)
			} else {
				ToolbarItem(placement: .primaryAction) { moreMenu(for: selectedLayout) }
			}
		}

		if #available(macOS 26, *) {
			ToolbarItem(placement: .primaryAction) { partSwitch }.sharedBackgroundVisibility(.hidden)
		} else {
			ToolbarItem(placement: .primaryAction) { partSwitch }
		}
	}

	private func moreMenu(for layout: Layout) -> some View {
		Menu("More", systemImage: "ellipsis") {
			Button("Use a template…") { showsTemplates = true }
			Button("Export…") { Dialogs.export(layout) }

			if layout.bundleID != nil {
				Divider()
				Button("Delete layout…", role: .destructive) { delete(layout) }
			}
		}
		.menuIndicator(.hidden)
		.help("More for this layout")
	}

	@ViewBuilder
	private var partSwitch: some View {
		switch page {
		case .general: padSwitch.hidden()
		case .pad, .layout: padSwitch
		case .bar: masterSwitch("Use Bar", isOn: $model.config.bar.enabled).help("Show or remove the widgets in the Dock")
		}
	}

	private var padSwitch: some View { masterSwitch("Use Pad", isOn: $model.config.enabled).help("Turn the pad on or off everywhere") }

	private func masterSwitch(_ title: String, isOn: Binding<Bool>) -> some View {
		HStack(spacing: 8) {
			Text(title).foregroundStyle(.secondary).accessibilityHidden(true)
			Toggle(title, isOn: isOn).toggleStyle(.switch).controlSize(.small).labelsHidden()
		}
		.padding(.trailing, 8)
	}

	private var detail: some View {
		Group {
			if let selectedLayout {
				LayoutPane(model: model, layout: binding(for: selectedLayout), part: part).id(selectedLayout.id)
			} else if page == .general {
				GeneralPane(model: model)
			} else if page == .bar {
				BarPane(model: model)
			} else {
				PadPane(model: model)
			}
		}
		.scrollContentBackground(isFlat ? .automatic : .hidden)
	}

	private func binding(for layout: Layout) -> Binding<Layout> {
		Binding { model.config.layouts.first { $0.id == layout.id } ?? layout } set: { model.updateLayout($0) }
	}

	private func addApp() {
		guard let url = Dialogs.chooseApp(), let bundleID = Bundle(url: url)?.bundleIdentifier else { return }
		if let existing = model.layout(forBundleID: bundleID) { return page = .layout(existing.id) }

		var layout = Layout(name: AppInfo.name(at: url), bundleID: bundleID)
		layout.copyParts(from: model.config.layouts[0])
		model.addLayout(layout)
		page = .layout(layout.id)
	}

	private func delete(_ layout: Layout) {
		guard Dialogs.confirm("Delete the \(layout.name) layout?", "That app will use the Everything layout. This can't be undone.", button: "Delete") else { return }

		if page == .layout(layout.id) { page = .pad }
		model.removeLayout(id: layout.id)
	}
}

/// SwiftUI's own materials only blur what is inside the window.
private struct WindowBlur: NSViewRepresentable {
	func makeNSView(context: Context) -> NSVisualEffectView {
		let view = NSVisualEffectView()
		view.material = .underWindowBackground
		view.blendingMode = .behindWindow
		view.state = .active
		return view
	}

	func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

struct LayoutLabel: View {
	let layout: Layout
	var title: String?

	var body: some View {
		Label {
			Text(title ?? layout.name).lineLimit(1)
		} icon: {
			if let bundleID = layout.bundleID {
				Image(nsImage: AppInfo.icon(for: bundleID)).resizable().scaledToFit().frame(width: 18, height: 18)
			} else {
				Image(systemName: "square.grid.2x2")
			}
		}
	}
}
