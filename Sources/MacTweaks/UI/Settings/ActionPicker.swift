import MacTweaksCore
import SwiftUI

/// Form rows: the action menu and, when the action needs them, its details.
struct ActionPicker: View {
	let title: String
	@Binding var action: PadAction
	/// A chosen kind that still misses its details. The old action stays saved until they are filled in.
	@State var unfinished: PadAction?

	private var shown: PadAction { unfinished ?? action }

	var body: some View {
		LabeledContent(title) {
			Menu {
				Toggle(isOn: isChosen(.none)) { Text(ActionCatalog.info(.none).title) }

				ForEach(ActionGroup.allCases.filter { $0 != .basic }, id: \.self) { group in
					Menu(group.rawValue) { ForEach(ActionCatalog.actions(in: group), id: \.self, content: option) }
				}
			} label: {
				Label(ActionCatalog.info(shown).title, systemImage: ActionCatalog.info(shown).symbol).labelStyle(.titleAndIcon)
			}
			.fixedSize()
			.accessibilityLabel("\(title), \(ActionCatalog.info(shown).title)")
		}
		.onChange(of: action) { unfinished = nil }

		ActionDetails(action: shown, save: finish)
	}

	private func option(_ option: PadAction) -> some View {
		let info = ActionCatalog.info(option)
		return Toggle(isOn: isChosen(option)) { Label(info.title, systemImage: info.symbol) }
	}

	private func isChosen(_ option: PadAction) -> Binding<Bool> {
		Binding { isSameKind(option, shown) } set: { _ in choose(option) }
	}

	private func isSameKind(_ first: PadAction, _ second: PadAction) -> Bool { ActionCatalog.info(first).title == ActionCatalog.info(second).title }

	private func choose(_ option: PadAction) {
		let isFinished = !ActionCatalog.info(option).group.needsDetails
		unfinished = isFinished || isSameKind(option, action) ? nil : option
		if isFinished { action = option }
	}

	private func finish(_ finished: PadAction) {
		unfinished = nil
		action = finished
	}
}

/// What an action needs besides its kind: an app, a file, a link, a Shortcut, keys or text.
struct ActionDetails: View {
	let action: PadAction
	let save: (PadAction) -> Void

	var body: some View {
		switch action {
		case .openApp(let bundleID):
			chosenItem("App", bundleID.isEmpty ? nil : AppInfo.name(for: bundleID)) {
				if let id = Dialogs.chooseApp().flatMap(Bundle.init(url:))?.bundleIdentifier { save(.openApp(bundleID: id)) }
			}
		case .openFile(let path): chosenItem("File", fileName(path)) { if let url = Dialogs.chooseFile() { save(.openFile(path: url.path)) } }
		case .openFolder(let path): chosenItem("Folder", fileName(path)) { if let url = Dialogs.chooseFolder() { save(.openFolder(path: url.path)) } }
		case .openLink(let url): LinkField(url: url) { save(.openLink(url: $0)) }
		case .shortcut(let combo):
			LabeledContent("Keys") { KeyRecorder(combo: combo == ActionCatalog.unsetCombo ? nil : combo) { save(.shortcut($0)) }.fixedSize() }
		case .typeText(let text):
			LabeledContent("Text") {
				TextField("Text", text: Binding(get: { text }, set: { save(.typeText($0)) }), prompt: Text("Text to type"), axis: .vertical).lineLimit(1...4).settingsField()
			}
		case .runShortcut(let name): ShortcutPicker(name: name) { save(.runShortcut(name: $0)) }
		default: EmptyView()
		}
	}

	private func fileName(_ path: String) -> String? { path.isEmpty ? nil : FileManager.default.displayName(atPath: path) }

	private func chosenItem(_ title: String, _ name: String?, choose: @escaping () -> Void) -> some View {
		LabeledContent(title) {
			HStack {
				Text(name ?? "None chosen").foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
				Button("Choose…", action: choose).accessibilityLabel("Choose \(title.lowercased())")
			}
		}
	}
}

private struct LinkField: View {
	let url: String
	let save: (String) -> Void

	@FocusState private var isFocused: Bool

	var body: some View {
		LabeledContent("Address") {
			TextField("Address", text: Binding(get: { url }, set: save), prompt: Text(verbatim: "https://example.com"))
				.focused($isFocused)
				.onSubmit(addScheme)
				.settingsField()
		}
		.onChange(of: isFocused) { if !isFocused { addScheme() } }
	}

	private func addScheme() { if !url.isEmpty, !url.contains(":") { save("https://\(url)") } }
}

private struct ShortcutPicker: View {
	let name: String
	let save: (String) -> Void

	@State private var names: [String]?
	@Environment(\.loadShortcuts) private var loadShortcuts

	var body: some View {
		Group {
			if let names, !options(names).isEmpty {
				LabeledContent("Shortcut") {
					Picker("Shortcut", selection: Binding(get: { name }, set: save)) {
						if name.isEmpty { Text("Choose…").tag("") }
						ForEach(options(names), id: \.self) { Text($0) }
					}
					.labelsHidden()
				}
			} else {
				LabeledContent("Shortcut") {
					Text(names == nil ? "Loading…" : "None found. Make one in the Shortcuts app.").foregroundStyle(.secondary)
				}
			}
		}
		.task { names = await loadShortcuts() }
	}

	/// Keeps a saved name in the list even when that Shortcut is gone.
	private func options(_ names: [String]) -> [String] { name.isEmpty || names.contains(name) ? names : [name] + names }
}
