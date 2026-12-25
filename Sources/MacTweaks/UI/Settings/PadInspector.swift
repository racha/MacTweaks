import MacTweaksCore
import SwiftUI

/// Every place in a layout that holds an action.
enum ActionSlot: Hashable { case button(PadButton.ID), shape(Shape.ID), up(PadEdge), down(PadEdge) }

extension Layout {
	/// Nil while the layout has no such place.
	subscript(slot: ActionSlot) -> PadAction? {
		get {
			switch slot {
			case .button(let id): return buttons.first { $0.id == id }?.action
			case .shape(let id): return shapes.first { $0.id == id }?.action
			case .up(let edge):
				guard case .custom(let up, _) = self[edge] else { return nil }
				return up
			case .down(let edge):
				guard case .custom(_, let down) = self[edge] else { return nil }
				return down
			}
		}
		set {
			guard let newValue, let old = self[slot] else { return }

			switch slot {
			case .button(let id): if let index = buttons.firstIndex(where: { $0.id == id }) { buttons[index].setAction(newValue) }
			case .shape(let id): if let index = shapes.firstIndex(where: { $0.id == id }) { shapes[index].action = newValue }
			case .up(let edge): self[edge] = .custom(up: newValue, down: self[.down(edge)] ?? old)
			case .down(let edge): self[edge] = .custom(up: self[.up(edge)] ?? old, down: newValue)
			}
		}
	}
}

private extension PadButton {
	static let newTitle = "New button"

	/// The title and symbol follow the action until the person changes the title.
	mutating func setAction(_ action: PadAction) {
		let (old, new) = (ActionCatalog.info(self.action), ActionCatalog.info(action))
		if ["", Self.newTitle, old.title].contains(title) { (title, symbol) = (new.title, new.symbol) }
		self.action = action
	}
}

/// The settings of the chosen part. Actions are chosen in place, in a list that takes over until it is done.
struct PadInspector: View {
	private static let width = 258.0
	private static let customID = "custom"

	let model: AppModel
	@Binding var layout: Layout
	@Binding var selection: PadSelection
	/// The place whose action is being chosen.
	@State var openSlot: ActionSlot?

	/// Chosen kinds that still miss their details. The old action stays saved until they are filled in.
	@State private var unfinished: [ActionSlot: PadAction] = [:]
	@Environment(\.settingsColors) private var colors
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	var body: some View {
		VStack(alignment: .leading, spacing: 0) {
			titleRow

			Text(help).text().foregroundStyle(colors.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 4).padding(.horizontal, 18)

			ZStack {
				if let openSlot {
					ActionList(chosen: shown(openSlot)) { choose($0, for: openSlot) }.transition(.move(edge: .trailing).combined(with: .opacity))
				} else {
					ScrollViewReader { scroller in
						ScrollView { settings.padding(EdgeInsets(top: 4, leading: 8, bottom: 12, trailing: 8)) }
							// Scroll bars that are always shown would make the rows narrower.
							.scrollIndicators(.never)
							.scrollBounceBehavior(.basedOnSize)
							.onChange(of: isCustomEdge, initial: true) { if isCustomEdge { scroller.scrollTo(Self.customID) } }
					}
						.transition(.move(edge: .leading).combined(with: .opacity))
				}
			}
			.frame(maxHeight: .infinity, alignment: .top)
			.mask(ScrollFade())
		}
		.padding(.top, 18)
		.frame(width: Self.width)
		.background(colors.panel)
		.clipShape(.rect(cornerRadius: 20))
		.overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(colors.outline).allowsHitTesting(false) }
		.labeledContentStyle(StackedLabelStyle())
		.accessibilityElement(children: .contain)
		.accessibilityLabel("Settings for the selected part")
		.onChange(of: layout) { old, new in
			unfinished = unfinished.filter { old[$0.key] == new[$0.key] && new[$0.key] != nil }
			if let openSlot, new[openSlot] == nil { self.openSlot = nil }
		}
	}

	// MARK: Title

	private var titleRow: some View {
		HStack(spacing: 8) {
			if openSlot != nil {
				Button { show(nil) } label: { IconLabel(symbol: "chevron.left", width: 26) }
					.buttonStyle(RowStyle())
					.accessibilityLabel("Back")
					.help("Back")
					.keyboardShortcut(.cancelAction)
					.padding(.leading, -8)
			}

			Text(title).font(.system(size: 16, weight: .semibold)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)

			if openSlot == nil, let isOn { Toggle(switchTitle, isOn: isOn).toggleStyle(SettingsSwitchStyle()) }
		}
		.frame(minHeight: 24)
		.padding(.leading, 18)
		.padding(.trailing, 14)
	}

	private var title: String {
		if let openSlot { return slotTitle(openSlot) }
		return switch selection.part {
		case .buttons: layout.buttonsEnabled ? "Button \(selection.buttonIndex(in: layout) + 1) of \(layout.buttons.count)" : "Top buttons"
		case .edge(let edge): edge.title
		case .shapes: "Shapes"
		case .hold: "Hold to use the pad"
		case .vibration: "Vibration and sound"
		case .screen: "On screen"
		}
	}

	private var help: String {
		if let openSlot { return slotHelp(openSlot) }
		return switch selection.part {
		case .buttons: layout.buttonsEnabled ? "Slide to it and lift to press." : "The top of the trackpad works as usual."
		case .edge(let edge): layout[edge] == nil ? "This edge works as usual." : edge == .bottom ? "Slide left or right along it." : "Slide up or down along it."
		case .shapes: layout.drawEnabled ? "Draw one in the middle to run its action." : "The middle works as usual."
		case .hold: "Choose one key, or several together."
		case .vibration: "For every layout."
		case .screen: "What you see while you hold the key."
		}
	}

	private var switchTitle: String {
		switch selection.part {
		case .buttons: "Top buttons"
		case .shapes: "Drawing"
		default: title
		}
	}

	private var isOn: Binding<Bool>? {
		switch selection.part {
		case .buttons: Binding { layout.buttonsEnabled } set: { isOn in
			if isOn, layout.buttons.isEmpty { addButton() }
			layout.buttonsEnabled = isOn
		}
		case .edge(let edge): Binding { layout[edge] != nil } set: { setEdge(edge, on: $0) }
		case .shapes: $layout.drawEnabled
		case .hold, .vibration, .screen: nil
		}
	}

	// MARK: Settings

	@ViewBuilder
	private var settings: some View {
		@Bindable var model = model
		switch selection.part {
		case .buttons: if layout.buttonsEnabled, let button { buttonSettings(button) }
		case .edge(let edge): if let action = layout[edge] { edgeSettings(edge, action) }
		case .shapes: if layout.drawEnabled { ShapeSettings(model: model, layout: $layout) { actionField($0, isCompact: true) } }
		case .hold: HoldSettings(activationKey: $model.config.activationKey)
		case .vibration: VibrationSettings(config: $model.config)
		case .screen: ScreenSettings(config: $model.config)
		}
	}

	private var button: PadButton? {
		let index = selection.buttonIndex(in: layout)
		return layout.buttons.indices.contains(index) ? layout.buttons[index] : nil
	}

	private func buttonSettings(_ button: PadButton) -> some View {
		VStack(alignment: .leading, spacing: 16) {
			ButtonActions(layout: $layout, index: selection.buttonIndex(in: layout), choose: { selection.buttonID = $0 }, add: addButton).padding(.vertical, -4).padding(.leading, -6)

			LabeledContent("Action") { actionField(.button(button.id)) }

			ButtonFields(button: $layout.buttons.element(button), showsWidth: (2...PadGeometry.maxWeightedButtons).contains(layout.buttons.count))
		}
		.padding(.top, 12)
		.padding(.horizontal, 10)
	}

	private func addButton() {
		let button = PadButton(title: PadButton.newTitle)
		layout.buttons.append(button)
		selection.buttonID = button.id
	}

	@ViewBuilder
	private func edgeSettings(_ edge: PadEdge, _ action: SliderAction) -> some View {
		VStack(spacing: 0) {
			ForEach(ActionCatalog.sliderGroups, id: \.self) { group in
				ListHeader(title: group)

				ForEach(ActionCatalog.sliderActions.filter { ActionCatalog.group($0) == group }, id: \.self) { option in
					// Titles, because a filled-in custom action still means "Custom".
					let isChosen = ActionCatalog.title(option) == ActionCatalog.title(action)
					ListRow(title: ActionCatalog.title(option), symbol: ActionCatalog.symbol(option), isChosen: isChosen) { if !isChosen { layout[edge] = option } }
				}
			}

			if isCustomEdge {
				VStack(spacing: 8) {
					actionField(.up(edge))
					actionField(.down(edge))
				}
				.padding(.vertical, 12)
				.padding(.horizontal, 10)
				.id(Self.customID)
			}
		}
	}

	private var isCustomEdge: Bool {
		guard case .edge(let edge) = selection.part, case .custom = layout[edge] else { return false }
		return true
	}

	private func setEdge(_ edge: PadEdge, on isOn: Bool) {
		if !isOn { selection.lastActions[layout.id, default: [:]][edge] = layout[edge] }
		layout[edge] = isOn ? selection.lastActions[layout.id]?[edge] ?? edge.defaultAction : nil
	}

	// MARK: Actions

	private func shown(_ slot: ActionSlot) -> PadAction { unfinished[slot] ?? layout[slot] ?? .none }

	/// Opens the action list. Below it are the details that some actions need.
	private func actionField(_ slot: ActionSlot, isCompact: Bool = false) -> some View {
		let action = shown(slot)
		return VStack(alignment: .leading, spacing: 8) {
			Button { show(slot) } label: {
				if isCompact { ShapeActionLabel(action: action) } else { ActionFieldLabel(prefix: slotPrefix(slot), action: action) }
			}
			.buttonStyle(RowStyle(radius: 9))
			.accessibilityLabel("\(slotPrefix(slot) ?? "Action"), \(ActionCatalog.info(action).title)")

			if ActionCatalog.info(action).group.needsDetails { ActionDetails(action: action) { finish($0, for: slot) }.padding(.bottom, isCompact ? 6 : 0) }
		}
		// The style of the label around this doesn't reach inside.
		.labeledContentStyle(StackedLabelStyle())
	}

	private func choose(_ option: PadAction, for slot: ActionSlot) {
		let info = ActionCatalog.info(option)
		let isSaved = info.title == layout[slot].map { ActionCatalog.info($0).title }
		unfinished[slot] = info.group.needsDetails && !isSaved ? option : nil
		if !info.group.needsDetails { layout[slot] = option }
		show(nil)
	}

	private func finish(_ action: PadAction, for slot: ActionSlot) {
		unfinished[slot] = nil
		layout[slot] = action
	}

	private func show(_ slot: ActionSlot?) { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { openSlot = slot } }

	private func slotPrefix(_ slot: ActionSlot) -> String? {
		switch slot {
		case .up(.bottom): "Slide right"
		case .down(.bottom): "Slide left"
		case .up: "Slide up"
		case .down: "Slide down"
		case .button, .shape: nil
		}
	}

	private func slotTitle(_ slot: ActionSlot) -> String {
		if case .shape(let id) = slot { return layout.shapes.first { $0.id == id }?.name ?? "" }
		return slotPrefix(slot) ?? "Action"
	}

	private func slotHelp(_ slot: ActionSlot) -> String {
		switch slot {
		case .button: button.map { $0.title.isEmpty ? "For this button." : "For \($0.title)." } ?? ""
		case .shape: "What it does when you draw it."
		case .up, .down: "Runs on every step."
		}
	}
}

private extension PadEdge {
	var defaultAction: SliderAction {
		switch self {
		case .left: .brightness
		case .right: .volume
		case .bottom: .scroll
		}
	}
}

/// Lets a scrolled list fade out instead of touching the text above it. At rest only the empty margin is there.
private struct ScrollFade: View {
	private static let height = 10.0

	var body: some View {
		VStack(spacing: 0) {
			LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: Self.height)
			Color.black
			LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: Self.height)
		}
	}
}

// MARK: Lists

/// Every action. "Do nothing" comes last.
private struct ActionList: View {
	private static let groups = ActionGroup.allCases.filter { $0 != .basic } + [.basic]

	let chosen: PadAction
	let choose: (PadAction) -> Void

	var body: some View {
		let chosenTitle = ActionCatalog.info(chosen).title
		ScrollViewReader { scroller in
			ScrollView {
				VStack(spacing: 0) {
					ForEach(Self.groups, id: \.self) { group in
						ListHeader(title: group.rawValue)

						ForEach(ActionCatalog.actions(in: group), id: \.self) { action in
							let info = ActionCatalog.info(action)
							ListRow(title: info.title + (group.needsDetails ? "…" : ""), symbol: info.symbol, isChosen: info.title == chosenTitle) { choose(action) }.id(info.title)
						}
					}
				}
				.padding(EdgeInsets(top: 4, leading: 8, bottom: 12, trailing: 8))
			}
			.scrollIndicators(.never)
			.onAppear { scroller.scrollTo(chosenTitle, anchor: .center) }
		}
	}
}

private struct ListHeader: View {
	let title: String

	var body: some View {
		FieldLabel(title: title).padding(EdgeInsets(top: 10, leading: 10, bottom: 3, trailing: 10)).frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
	}
}

private struct ListRow: View {
	let title: String
	let symbol: String
	let isChosen: Bool
	let choose: () -> Void

	@Environment(\.settingsColors) private var colors

	var body: some View {
		Button(action: choose) {
			HStack(spacing: 10) {
				RowSymbol(name: symbol)

				Text(title).text(13, isChosen ? .semibold : .regular).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)

				if isChosen { Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).accessibilityHidden(true) }
			}
			.padding(.horizontal, 10)
			.frame(height: 30)
		}
		.buttonStyle(RowStyle(fill: isChosen ? colors.chosenRow : .clear))
		.accessibilityAddTraits(isChosen ? .isSelected : [])
	}
}

private struct ActionFieldLabel: View {
	/// Which direction the action belongs to, for an edge with two.
	let prefix: String?
	let action: PadAction

	@Environment(\.settingsColors) private var colors

	var body: some View {
		let info = ActionCatalog.info(action)
		HStack(spacing: 10) {
			if let prefix { Text(prefix).text().foregroundStyle(colors.secondary).fixedSize() } else { RowSymbol(name: info.symbol) }

			Text(info.title).text(13, .semibold).lineLimit(1).frame(maxWidth: .infinity, alignment: prefix == nil ? .leading : .trailing)

			Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).accessibilityHidden(true)
		}
		.fieldBox()
	}
}

// MARK: Settings for all layouts

private struct HoldSettings: View {
	/// In the order of a Mac keyboard.
	private static let kinds: [ModifierKind] = [.control, .option, .shift, .command, .fn]

	@Binding var activationKey: ActivationKey

	var body: some View {
		VStack(alignment: .leading, spacing: 18) {
			LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 10) {
				ForEach(Self.kinds, id: \.self) { kind in KeyCap(kind: kind, isOn: isOn(kind), isLast: activationKey.keys.map(\.kind) == [kind]) }
			}

			ForEach(Self.kinds.filter { $0 != .fn }, id: \.self) { kind in
				if let index = activationKey.keys.firstIndex(where: { $0.kind == kind }) {
					let title = activationKey.keys.count == 1 ? "Which side of the keyboard" : "\(kind.title) key"
					LabeledContent(title) { Segments(title: title, options: [KeySide.left, .right, .either].map { ($0, $0.title) }, selection: side(at: index)) }
				}
			}
		}
		.padding(.top, 14)
		.padding(.horizontal, 10)
	}

	private func isOn(_ kind: ModifierKind) -> Binding<Bool> {
		Binding { activationKey.keys.contains { $0.kind == kind } } set: { isOn in
			var keys = activationKey.keys.filter { $0.kind != kind }
			if isOn { keys.append(ModifierKey(kind: kind)) }
			if !keys.isEmpty { activationKey.keys = Self.kinds.compactMap { kind in keys.first { $0.kind == kind } } }
		}
	}

	private func side(at index: Int) -> Binding<KeySide> {
		Binding { activationKey.keys.indices.contains(index) ? activationKey.keys[index].side : .either } set: { activationKey.keys[index].side = $0 }
	}
}

private struct KeyCap: View {
	let kind: ModifierKind
	@Binding var isOn: Bool
	/// The only chosen key can't be switched off.
	let isLast: Bool

	@Environment(\.settingsColors) private var colors

	var body: some View {
		Button { isOn.toggle() } label: {
			VStack(spacing: 2) {
				Group { if kind == .fn { Image(systemName: "globe") } else { Text(kind.symbol) } }.font(.system(size: 17)).frame(height: 20)
				Text(kind == .fn ? kind.symbol : kind.title.lowercased()).text(12)
			}
			.foregroundStyle(isOn ? SettingsColors.onTint : colors.text)
			.frame(maxWidth: .infinity, minHeight: 58)
			.background { KeyFace(radius: 11, fill: isOn ? SettingsColors.accent : colors.key) }
			.contentShape(.rect(cornerRadius: 11))
			.contentShape(.focusEffect, .rect(cornerRadius: 11))
		}
		.buttonStyle(LiftStyle())
		.accessibilityLabel(kind.title)
		.accessibilityAddTraits(isOn ? .isSelected : [])
		.help(isLast ? "\(kind.title). At least one key stays on." : kind.title)
	}
}

private struct VibrationSettings: View {
	@Binding var config: Config

	@Environment(\.settingsColors) private var colors

	var body: some View {
		VStack(alignment: .leading, spacing: 20) {
			SwitchRow(title: "Vibrations", message: "Feel edges, buttons and shapes.", isOn: $config.haptics)

			if config.haptics {
				slider("Strength", VibrationNames.strength(config.hapticStrength), $config.hapticStrength)

				slider("Bumps while sliding", VibrationNames.bumps(config.hapticSpacing), $config.hapticSpacing)
			}

			colors.line.frame(height: 1)

			SwitchRow(title: "Volume sound", message: "The macOS sound on every step.", isOn: $config.volumeSound)
		}
		.padding(.top, 16)
		.padding(.horizontal, 10)
	}

	private func slider(_ title: String, _ value: String, _ setting: Binding<Int>) -> some View {
		let range = Double(Config.hapticRange.lowerBound)...Double(Config.hapticRange.upperBound)
		return VStack(spacing: 6) {
			HStack {
				Text(title)
				Spacer()
				Text(value).foregroundStyle(colors.secondary)
			}
			.text()
			.accessibilityHidden(true)

			SettingsSlider(title: title, spoken: value, range: range, step: 1, value: Binding { Double(setting.wrappedValue) } set: { setting.wrappedValue = Int($0.rounded()) }).padding(.bottom, 4)
		}
	}
}

private struct SwitchRow: View {
	let title: String
	let message: String
	@Binding var isOn: Bool

	@Environment(\.settingsColors) private var colors

	var body: some View {
		HStack(spacing: 12) {
			VStack(alignment: .leading, spacing: 0) {
				Text(title).text(13, .semibold)
				Text(message).font(.system(size: 12)).lineSpacing(3.5).foregroundStyle(colors.secondary).fixedSize(horizontal: false, vertical: true).padding(.vertical, 1.5)
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			.accessibilityHidden(true)

			Toggle(title, isOn: $isOn).toggleStyle(SettingsSwitchStyle()).accessibilityHint(message)
		}
	}
}

private struct ScreenSettings: View {
	@Binding var config: Config

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			ForEach([IndicatorMode.indicator, .wholePad, .none], id: \.self) { mode in ModeRow(mode: mode, isChosen: config.indicatorMode == mode) { config.indicatorMode = mode } }

			if config.indicatorMode != .none {
				LabeledContent("Where") {
					Segments(title: "Where", options: [(IndicatorPlacement.bottomOfScreen, "Bottom"), (.besidePointer, "By the pointer")], selection: $config.indicatorPlacement)
				}
				.padding(.top, 8)
				.padding(.horizontal, 6)
			}
		}
		.padding(.top, 14)
		.padding(.horizontal, 4)
	}
}

private struct ModeRow: View {
	let mode: IndicatorMode
	let isChosen: Bool
	let choose: () -> Void

	@Environment(\.settingsColors) private var colors

	var body: some View {
		Button(action: choose) {
			HStack(spacing: 14) {
				picture

				Text(mode.name).text(13, .semibold)
			}
			.padding(.horizontal, 12)
			.frame(maxWidth: .infinity, minHeight: 74, alignment: .leading)
			.plate(isChosen ? colors.picked : colors.field, radius: 14, ring: isChosen ? 2 : 0)
		}
		.buttonStyle(LiftStyle())
		.accessibilityAddTraits(isChosen ? .isSelected : [])
	}

	/// The screen with what shows on it.
	private var picture: some View {
		Path { path in
			switch mode {
			case .indicator: path.addLines([CGPoint(x: 32, y: 41), CGPoint(x: 44, y: 41)])
			case .wholePad:
				path.addRect(CGRect(x: 22, y: 22, width: 32, height: 20))
				path.addLines([CGPoint(x: 22, y: 28), CGPoint(x: 54, y: 28)])
				path.addLines([CGPoint(x: 29, y: 28), CGPoint(x: 29, y: 42)])
				path.addLines([CGPoint(x: 47, y: 28), CGPoint(x: 47, y: 42)])
			case .none: break
			}
		}
		.stroke(colors.wallText, style: StrokeStyle(lineWidth: mode == .indicator ? 5 : 2, lineCap: .round, lineJoin: .round))
		.frame(width: 76, height: 50)
		.background(colors.wall, in: .rect(cornerRadius: 8))
		.accessibilityHidden(true)
	}
}

extension Binding {
	/// One element by id. Keeps returning the last known element while a view of a deleted one goes away.
	func element<Element: Identifiable>(_ element: Element) -> Binding<Element> where Value == [Element] {
		Binding<Element> { wrappedValue.first { $0.id == element.id } ?? element } set: { newValue in
			guard let index = wrappedValue.firstIndex(where: { $0.id == element.id }) else { return }
			wrappedValue[index] = newValue
		}
	}
}
