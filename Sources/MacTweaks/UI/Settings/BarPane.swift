import MacTweaksCore
import SwiftUI

/// What the Bar page can ask for besides changing settings.
struct BarActions {
	var repair: () -> Void = {}
	var removeSpaces: () -> Void = {}
	var showBackup: () -> Void = {}
}

extension DockSpaceStatus.Problem {
	/// Short enough for the menu.
	var title: String {
		switch self {
		case .sideDock: "The Dock is at the side"
		case .tilesChanged: "The spaces in the Dock changed"
		case .marksLost: "Unknown blank spaces in the Dock"
		case .unreadable: "The Dock's settings can't be read"
		case .noBackup: "The Dock can't be backed up"
		case .notWritten: "The Dock's settings can't be changed"
		case .changedMeanwhile: "Another change got in the way"
		case .dockGone: "The Dock didn't come back"
		case .tooManyRestarts: "Too many Dock restarts"
		}
	}

	var message: String {
		switch self {
		case .sideDock: "Bar needs the Dock at the bottom of the screen. Change that in System Settings, under Desktop & Dock."
		case .tilesChanged: "Some of the widgets' spaces were moved or removed. Repair puts them back and restarts the Dock."
		case .marksLost: "They may belong to Bar, but MacTweaks can't be sure, so it leaves the Dock alone. Drag them out of the Dock to remove them."
		case .unreadable: "Nothing in the Dock was changed."
		case .noBackup: "MacTweaks saves a copy of the Dock's settings before it changes them. That didn't work, so nothing was changed."
		case .notWritten: "macOS didn't save the new settings."
		case .changedMeanwhile: "The Dock's items were changed at the same moment, so MacTweaks stopped."
		case .dockGone: "It didn't start again within 5 seconds."
		case .tooManyRestarts: "MacTweaks restarts the Dock at most 3 times a minute. Wait a moment, then try again."
		}
	}
}

struct BarPane: View {
	@Bindable var model: AppModel

	@Environment(\.allowAccessibility) private var allowAccessibility
	@Environment(\.barActions) private var actions

	var body: some View {
		VStack(spacing: 0) {
			StatusLine(text: status.text, color: status.color)

			form
		}
		.navigationTitle("Bar")
	}

	private var status: (text: String, color: Color) {
		if let problem = MenuBarController.barProblem(in: model) { return (problem, .orange) }
		if model.barStatus.isEditing { return ("Updating the Dock…", .orange) }
		guard model.config.bar.enabled else { return ("Bar is off.", .gray) }
		return model.config.bar.widgets.isEmpty ? ("Add a widget to start.", .gray) : ("Ready. Click a widget, or hold it to open its card.", .green)
	}

	private var form: some View {
		Form {
			problems

			if !model.config.bar.enabled, !model.barStatus.hasBackup {
				Section { Text("Bar adds blank spaces to your Dock for the widgets and restarts it, which takes about a second.").foregroundStyle(.secondary) }
			}

			WidgetSection(widgets: $model.config.bar.widgets, bar: model.config.bar)
		}
		.formStyle(.grouped)
	}

	@ViewBuilder
	private var problems: some View {
		let status = model.barStatus
		if !model.accessibilityGranted {
			ProblemSection(title: "MacTweaks needs Accessibility", message: "Bar uses it to see where the Dock shows its spaces.") {
				Button("Allow Accessibility…", action: allowAccessibility).buttonStyle(.borderedProminent)
			}
		}

		if let problem = status.problem {
			ProblemSection(title: problem.title, message: problem.message) {
				switch problem {
				case .sideDock: EmptyView()
				case .marksLost: Button("Show Dock settings backup in Finder", action: actions.showBackup)
				case .tilesChanged: Button("Repair", action: actions.repair)
				default: Button("Try again", action: actions.repair)
				}
			}
		}

		if status.hasTiles, !status.isEditing, !model.config.bar.enabled || !model.accessibilityGranted || status.problem != nil {
			Section {
				LabeledContent {
					Button("Remove spaces from Dock", action: actions.removeSpaces)
				} label: {
					Text("The widgets' spaces are still in the Dock.")
					Text(model.config.bar.enabled ? "Removing them turns Bar off and restarts the Dock." : "Removing them restarts the Dock.")
				}
			}
		}
	}
}

private struct WidgetSection: View {
	@Binding var widgets: [WidgetKind]
	let bar: BarConfig

	private var isFull: Bool { bar.usedTiles >= BarConfig.maxTiles }

	var body: some View {
		Section {
			ForEach(widgets, id: \.self) { kind in
				WidgetRow(kind: kind) { widgets.removeAll { $0 == kind } }
					.contentShape(.rect)
					.draggable(kind.rawValue)
					.dropDestination(for: String.self) { names, _ in names.first.flatMap(WidgetKind.init).map { move($0, to: kind) } ?? false }
					.contextMenu { moveButtons(kind) }
					.accessibilityElement(children: .contain)
					.accessibilityActions { moveButtons(kind) }
			}

			if widgets.isEmpty { Text("No widgets yet.").foregroundStyle(.secondary) }

			addMenu
		} header: {
			Text("Widgets")
		} footer: {
			Text(isFull ? "All \(BarConfig.maxTiles) spaces are used. Remove a widget to add another." : "\(bar.usedTiles) of \(BarConfig.maxTiles) spaces used. Drag to change the order.")
				.foregroundStyle(.secondary)
		}
	}

	@ViewBuilder
	private func moveButtons(_ kind: WidgetKind) -> some View {
		if let index = widgets.firstIndex(of: kind) {
			if index > 0 { Button("Move left") { widgets.swapAt(index, index - 1) } }
			if index < widgets.count - 1 { Button("Move right") { widgets.swapAt(index, index + 1) } }
		}
	}

	private var addMenu: some View {
		Menu("Add widget") {
			ForEach(WidgetKind.allCases.filter { !widgets.contains($0) }, id: \.self) { kind in
				let reason = BarWidgets.type(of: kind).unavailable ?? (bar.hasRoom(for: kind) ? nil : "needs \(kind.tiles) spaces")
				Button(reason.map { "\(kind.title) (\($0))" } ?? kind.title, systemImage: kind.symbol) { widgets.append(kind) }.disabled(reason != nil)
			}
		}
		.fixedSize()
		.disabled(isFull)
	}

	/// The dragged widget takes the place of the one it is dropped on.
	private func move(_ kind: WidgetKind, to target: WidgetKind) -> Bool {
		guard kind != target, let from = widgets.firstIndex(of: kind), let to = widgets.firstIndex(of: target) else { return false }

		widgets.move(fromOffsets: [from], toOffset: to > from ? to + 1 : to)
		return true
	}
}

private struct WidgetRow: View {
	let kind: WidgetKind
	let remove: () -> Void

	var body: some View {
		HStack(spacing: 12) {
			Image(systemName: kind.symbol).font(.title3).frame(width: 26).accessibilityHidden(true)

			VStack(alignment: .leading, spacing: 1) {
				Text(kind.title)
				Text(kind.summary).font(.callout).foregroundStyle(.secondary)
			}

			Spacer()

			IconButton(title: "Remove \(kind.title)", symbol: "minus.circle", action: remove)

			Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary).accessibilityHidden(true)
		}
	}
}
