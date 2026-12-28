import MacTweaksCore
import SwiftUI

/// What the Bar page can ask for besides changing settings.
struct BarActions {
	var repair: () -> Void = {}
	var removeSpaces: () -> Void = {}
	/// Every blank space right of the Dock's divider, the person's own too.
	var removeBlankSpaces: () -> Void = {}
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
		case .notShown: "The widgets' spaces can't be found in the Dock"
		}
	}

	var message: String {
		switch self {
		case .sideDock: "Bar needs the Dock at the bottom of the screen. Change that in System Settings, under Desktop & Dock."
		case .tilesChanged: "Some of the widgets' spaces were moved or removed. Repair puts them back and restarts the Dock."
		case .marksLost: "MacTweaks can't tell if they are Bar's, so it leaves the Dock alone. Removing takes out every blank space right of the Dock's divider, your own too, turns Bar off and restarts the Dock."
		case .unreadable: "Nothing in the Dock was changed."
		case .noBackup: "MacTweaks saves a copy of the Dock's settings before it changes them. That didn't work, so nothing was changed."
		case .notWritten: "macOS didn't save the new settings."
		case .changedMeanwhile: "The Dock's items were changed at the same moment, so MacTweaks stopped."
		case .dockGone: "It didn't start again within 5 seconds."
		case .tooManyRestarts: "MacTweaks restarts the Dock at most 3 times a minute. Wait a moment, then try again."
		case .notShown: "The Dock on screen doesn't match its settings. Repair restarts the Dock, so it reads them again."
		}
	}
}

private extension WidgetKind {
	/// A few words for the card. VoiceOver reads the whole `summary`.
	var note: String {
		switch self {
		case .nowPlaying: "Song and controls"
		case .timer: "Counts down"
		case .battery: "Charge, time left"
		case .upNext: "Next event"
		case .activity: "Processor, memory"
		case .sound: "Volume, output"
		case .keepAwake: "Stops sleep"
		case .clipboard: "Last 20 texts"
		case .calculator: "Quick sums"
		case .note: "Always at hand"
		}
	}

	var tint: Color {
		switch self {
		case .nowPlaying: Color(hex: 0xD9476AFF)
		case .timer: Color(hex: 0xC2700FFF)
		case .battery, .activity: Color(hex: 0x2B8A50FF)
		case .upNext: Color(hex: 0xB3422EFF)
		case .sound: SettingsColors.accent
		case .keepAwake: Color(hex: 0x8F6B00FF)
		case .clipboard: Color(hex: 0x5C5F6BFF)
		case .calculator: Color(hex: 0x7A56C2FF)
		case .note: Color(hex: 0xA8740AFF)
		}
	}

	var spaces: String { tiles == 1 ? "1 space" : "\(tiles) spaces" }
}

/// Sizes in the Dock preview for a number of widgets. They get narrower when there are more than fit.
struct DockPreviewMetrics {
	static let tileHeight = 48.0
	static let appSide = 36.0
	static let height = 74.0
	static let padding = 12.0
	private static let widestUnit = 38.0
	/// What a tile is wider than its spaces.
	private static let extra = 8.0

	let gap: Double
	private let unit: Double

	init(_ widgets: [WidgetKind], in width: Double) {
		let tiles = Double(max(widgets.reduce(0) { $0 + $1.tiles }, 1))
		func unit(gap: Double) -> Double { (width - Self.fixedWidth(widgets.count, gap: gap) - Self.extra * Double(widgets.count)) / tiles }
		gap = unit(gap: 7) < Self.widestUnit ? 4 : 7
		self.unit = max(min(unit(gap: gap), Self.widestUnit), 0)
	}

	func width(of kind: WidgetKind) -> Double { Double(kind.tiles) * unit + Self.extra }

	/// The place in `others` where the gap for `kind` would be closest to `x`, counted from the middle of the Dock.
	/// Every place is measured in the Dock as it would be then, because the Dock is centred and the tiles on screen move with the gap.
	static func index(for kind: WidgetKind, among others: [WidgetKind], at x: Double, in width: Double) -> Int {
		let metrics = DockPreviewMetrics(others + [kind], in: width)
		let total = fixedWidth(others.count + 1, gap: metrics.gap) + (others + [kind]).reduce(0) { $0 + metrics.width(of: $1) }
		let first = -total / 2 + padding + 2 * appSide + 1 + 3 * metrics.gap
		let starts = others.reduce(into: [first]) { $0.append($0[$0.count - 1] + metrics.width(of: $1) + metrics.gap) }
		return starts.indices.min { abs(starts[$0] + metrics.width(of: kind) / 2 - x) < abs(starts[$1] + metrics.width(of: kind) / 2 - x) } ?? 0
	}

	/// The padding, three neutral tiles, two lines and all gaps.
	private static func fixedWidth(_ count: Int, gap: Double) -> Double { 2 * padding + 3 * appSide + 2 + Double(count + 4) * gap }
}

/// What the page shows and what a drag does to it. The pointer is on its own, so that a move only reaches the tile below it.
@MainActor
@Observable
private final class BarEditor {
	struct Drag: Equatable {
		let kind: WidgetKind
		let isFromDock: Bool
		/// The place among the other widgets. Nil outside the preview.
		var index: Int?

		var isLeaving: Bool { isFromDock && index == nil }
	}

	static let sidePadding = 16.0
	private static let escapeKeyCode: UInt16 = 53

	let model: AppModel
	var selected: WidgetKind?
	private(set) var drag: Drag?
	/// For the pointer's shape, without following the drag's place.
	private(set) var isDragging = false
	private(set) var pointer = CGPoint.zero

	@ObservationIgnored var previewFrame = CGRect.zero
	/// Escape ends a drag before the button is up.
	@ObservationIgnored private var isCancelled = false
	@ObservationIgnored private var keyMonitor: Any?

	init(model: AppModel) { self.model = model }

	var bar: BarConfig { model.shownBar }
	var widgets: [WidgetKind] { bar.widgets }
	var dockWidth: Double { previewFrame.width - 2 * Self.sidePadding }

	/// With the dragged widget at the place where it would land.
	var previewed: [WidgetKind] { drag.flatMap { drag in drag.index.map { placed(drag.kind, at: $0) } } ?? widgets }

	func toggle(_ kind: WidgetKind) { if widgets.contains(kind) { remove(kind) } else { change(to: widgets + [kind]) } }

	func remove(_ kind: WidgetKind) {
		selected = nil
		change(to: widgets.filter { $0 != kind })
	}

	func move(_ kind: WidgetKind, by offset: Int) {
		var kinds = widgets
		guard let index = kinds.firstIndex(of: kind), kinds.indices.contains(index + offset) else { return }

		kinds.swapAt(index, index + offset)
		change(to: kinds)
	}

	// MARK: Dragging

	func begin() { isCancelled = false }

	func drag(_ kind: WidgetKind, isFromDock: Bool, to point: CGPoint) {
		guard !isCancelled else { return }

		pointer = point
		let next = Drag(kind: kind, isFromDock: isFromDock, index: index(of: kind, at: point))
		guard next != drag else { return }

		if drag == nil {
			(selected, isDragging) = (nil, true)
			watchKeys()
		}
		drag = next
	}

	/// The only change that a drag makes.
	func drop(_ kind: WidgetKind, isFromDock: Bool, at point: CGPoint) {
		guard !isCancelled else { return }

		// A removed tile is gone before its gesture could report the end.
		defer { end() }
		if let index = index(of: kind, at: point) { change(to: placed(kind, at: index)) } else if isFromDock { remove(kind) }
	}

	func end() {
		guard isDragging else { return }

		(drag, isDragging) = (nil, false)
		if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
		keyMonitor = nil
	}

	func cancel() {
		guard isDragging else { return }

		isCancelled = true
		end()
	}

	private func change(to kinds: [WidgetKind]) { model.editBar { $0.change(to: kinds) } }

	private func placed(_ kind: WidgetKind, at index: Int) -> [WidgetKind] {
		var kinds = widgets.filter { $0 != kind }
		kinds.insert(kind, at: min(index, kinds.count))
		return kinds
	}

	private func index(of kind: WidgetKind, at point: CGPoint) -> Int? {
		guard previewFrame.contains(point) else { return nil }
		return DockPreviewMetrics.index(for: kind, among: widgets.filter { $0 != kind }, at: point.x - previewFrame.midX, in: dockWidth)
	}

	private func watchKeys() {
		keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
			guard event.keyCode == Self.escapeKeyCode else { return event }

			MainActor.assumeIsolated { self?.cancel() }
			return nil
		}
	}
}

struct BarPane: View {
	fileprivate static let space = "bar"

	let model: AppModel

	@State private var editor: BarEditor
	@State private var problemsHeight = 0.0

	init(model: AppModel) {
		self.model = model
		_editor = State(initialValue: BarEditor(model: model))
	}

	var body: some View {
		VStack(spacing: 0) {
			BarTopRow(model: model)

			GeometryReader { proxy in
				let height = proxy.size.height
				let room = height - problemsHeight
				// Banners take the room of the preview first, then of the cards.
				let density = room < BarDensity.roomy.minHeight ? BarDensity.tight : .roomy
				ScrollView {
					VStack(spacing: 0) {
						BarProblems(model: model).onGeometryChange(for: Double.self) { $0.size.height } action: { problemsHeight = $0 }

						VStack(spacing: density.gap) {
							DockPreview(editor: editor, density: density)

							WidgetCards(editor: editor, density: density)
						}
						.padding(density.padding)
						.opacity(model.config.bar.enabled ? 1 : 0.4)
						.frame(height: max(room, density.minHeight))
					}
				}
				.scrollDisabled(room >= density.minHeight)
				.scrollIndicators(room >= density.minHeight ? .never : .automatic)
			}
		}
		.coordinateSpace(.named(Self.space))
		.overlay(alignment: .topLeading) { FloatingTile(editor: editor) }
		.onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in editor.cancel() }
		.onDisappear { editor.cancel() }
	}
}

/// Sizes for a window with enough height, and for a low one with banners.
private struct BarDensity {
	static let roomy = BarDensity(gap: 18, padding: EdgeInsets(top: 14, leading: 24, bottom: 22, trailing: 20), lineGap: 12, cardHeight: 108)
	static let tight = BarDensity(gap: 12, padding: EdgeInsets(top: 12, leading: 24, bottom: 14, trailing: 20), lineGap: 2, cardHeight: 88)
	static let cardGap = 9.0
	static let lineHeight = 32.0
	/// The line below the Dock in the preview.
	private static let spacesHeight = 18.0

	let gap: Double
	let padding: EdgeInsets
	let lineGap: Double
	let cardHeight: Double

	var isTight: Bool { cardHeight < Self.roomy.cardHeight }
	private var previewHeight: Double { Self.lineHeight + DockPreviewMetrics.height + Self.spacesHeight + 2 * lineGap }
	var minHeight: Double { padding.top + previewHeight + gap + 2 * cardHeight + Self.cardGap + padding.bottom }
}

private struct BarTopRow: View {
	let model: AppModel

	@Environment(\.settingsColors) private var colors

	private var needsRestart: Bool { model.shownBar.usedTiles != model.config.bar.usedTiles }

	var body: some View {
		TopRow {
			Text("Your Dock").font(.system(size: 16, weight: .semibold)).fixedSize().allowsHitTesting(false).accessibilityAddTraits(.isHeader)

			Spacer(minLength: 12)

			if model.barDraft != nil {
				ViewThatFits(in: .horizontal) {
					if needsRestart { Text("Restarts the Dock for about a second").text(12).foregroundStyle(colors.secondary).fixedSize().allowsHitTesting(false) }

					Color.clear.frame(width: 0, height: 0)
				}
				.padding(.trailing, 6)

				Button { model.editBar { $0.discard() } } label: { Text("Discard").text().padding(.horizontal, 12).frame(height: 30) }
					.buttonStyle(RowStyle(radius: 9, fill: colors.card))
					.help("Go back to the widgets in your Dock")

				Button("Apply changes") { model.editBar { $0.apply() } }
					.buttonStyle(AccentStyle(height: 30))
					.keyboardShortcut(.defaultAction)
					.disabled(model.barStatus.isEditing)
					.help("Change your Dock now")
					.padding(.trailing, 8)
			}

			Toggle("Use Bar", isOn: Binding { model.config.bar.enabled } set: { isOn in model.editBar { $0.setEnabled(isOn) } })
				.toggleStyle(SettingsSwitchStyle())
				.help("Show or remove the widgets in the Dock")
		}
	}
}

private struct BarProblems: View {
	let model: AppModel

	@Environment(\.allowAccessibility) private var allowAccessibility
	@Environment(\.barActions) private var actions
	@Environment(\.settingsColors) private var colors

	var body: some View {
		let status = model.barStatus
		VStack(spacing: 0) {
			if model.needsMoving {
				MoveBanner()
			} else if !model.accessibilityGranted {
				Banner(title: "MacTweaks needs Accessibility", message: "Bar uses it to see where the Dock shows its spaces.") { Button("Allow Accessibility…", action: allowAccessibility) }
			}

			if let problem = status.problem {
				Banner(title: problem.title, message: problem.message) {
					switch problem {
					case .sideDock: EmptyView()
					case .marksLost:
						Button(action: actions.showBackup) { Text("Show backup").text().padding(.horizontal, 12).frame(height: 32) }
							.buttonStyle(RowStyle(radius: 9, fill: colors.card))
							.help("Show the copy of your Dock's settings from before Bar in Finder")

						Button("Remove blank spaces", action: actions.removeBlankSpaces)
					case .tilesChanged, .notShown: Button("Repair", action: actions.repair)
					default: Button("Try again", action: actions.repair)
					}
				}
			}

			if status.hasTiles, !status.isEditing, status.problem != .notShown, !model.config.bar.enabled || !model.accessibilityGranted || status.problem != nil {
				let message = model.config.bar.enabled ? "Removing them turns Bar off and restarts the Dock." : "Removing them restarts the Dock."
				Banner(title: "The widgets' spaces are still in the Dock", message: message, isNeutral: true) { Button("Remove spaces from Dock", action: actions.removeSpaces) }
			}
		}
		.frame(maxWidth: .infinity)
	}
}

// MARK: Preview

private struct DockPreview: View {
	let editor: BarEditor
	let density: BarDensity

	@Environment(\.settingsColors) private var colors

	var body: some View {
		VStack(spacing: density.lineGap) {
			PreviewLine(editor: editor).frame(height: BarDensity.lineHeight)

			GeometryReader { proxy in DockPicture(editor: editor, width: proxy.size.width).frame(width: proxy.size.width) }.frame(height: DockPreviewMetrics.height)

			UsedSpaces(count: editor.bar.usedTiles)
		}
		.padding(.horizontal, BarEditor.sidePadding)
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.background(colors.wall, in: .rect(cornerRadius: 25))
		.overlay { RoundedRectangle(cornerRadius: 25).strokeBorder(colors.outline).allowsHitTesting(false) }
		.overlay { TargetRing(editor: editor) }
		.foregroundStyle(colors.wallText)
		.onGeometryChange(for: CGRect.self) { $0.frame(in: .named(BarPane.space)) } action: { editor.previewFrame = $0 }
		.accessibilityElement(children: .contain)
		.accessibilityLabel("Widgets in your Dock")
	}
}

/// Around the preview while something can be dropped. Always there, because drawing it anew would cost a frame.
private struct TargetRing: View {
	let editor: BarEditor

	@Environment(\.settingsColors) private var colors

	var body: some View { RoundedRectangle(cornerRadius: 25).strokeBorder(colors.ring, lineWidth: 2).opacity(editor.drag?.index == nil ? 0 : 1).allowsHitTesting(false) }
}

/// What to do, or what can be done with the chosen widget.
private struct PreviewLine: View {
	let editor: BarEditor

	var body: some View {
		let widgets = editor.widgets
		if let selected = editor.selected, let index = widgets.firstIndex(of: selected), editor.drag == nil {
			HStack(spacing: 4) {
				Text(selected.title).text(13, .semibold).padding(.trailing, 8)

				Button("← Move") { editor.move(selected, by: -1) }.accessibilityLabel("Move left").disabled(index == 0)

				Button("Move →") { editor.move(selected, by: 1) }.accessibilityLabel("Move right").disabled(index == widgets.count - 1)

				Button("Remove") { editor.remove(selected) }
			}
			.buttonStyle(PreviewButtonStyle())
		} else {
			Text(hint).text().lineLimit(1).minimumScaleFactor(0.8)
		}
	}

	private var hint: String {
		let model = editor.model
		if let drag = editor.drag { return drag.isLeaving ? "Let go to remove" : drag.index != nil ? "Drop it where you want it" : "Drag widgets into your Dock" }
		if model.barStatus.isEditing { return "Updating the Dock…" }
		guard model.config.bar.enabled else {
			return model.barStatus.hasBackup ? "Bar is off, so your Dock has no widgets." : "Bar adds blank spaces to your Dock and restarts it, which takes about a second."
		}
		if model.barDraft != nil { return "Not in your Dock yet" }
		return editor.widgets.isEmpty ? "No widgets yet. Drag one into your Dock" : "Drag widgets into your Dock"
	}
}

private struct UsedSpaces: View {
	let count: Int

	@Environment(\.settingsColors) private var colors

	var body: some View {
		HStack(spacing: 4) {
			ForEach(0..<BarConfig.maxTiles, id: \.self) { Capsule().fill(colors.wallText).opacity($0 < count ? 1 : 0.28).frame(width: 14, height: 5) }

			Text("\(count) of \(BarConfig.maxTiles) spaces used").text(12).padding(.leading, 8)
		}
		.accessibilityElement(children: .combine)
	}
}

private struct DockPicture: View {
	let editor: BarEditor
	let width: Double

	@Environment(\.settingsColors) private var colors
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	var body: some View {
		let (kinds, drag) = (editor.previewed, editor.drag)
		// A tile on its way out keeps its view, because its gesture ends with it.
		let leaving = drag.flatMap { $0.isLeaving ? $0.kind : nil }
		let metrics = DockPreviewMetrics(kinds.filter { $0 != leaving }, in: width)
		HStack(spacing: metrics.gap) {
			neutralTile(0x5B84C9FF)
			neutralTile(0x8B78C4FF)
			colors.track.frame(width: 1, height: 42)

			// Each tile brings its own gap, so one that is leaving takes no room at all.
			HStack(spacing: 0) {
				ForEach(kinds, id: \.self) { kind in
					let isLeaving = kind == leaving
					DockTile(editor: editor, kind: kind, width: metrics.width(of: kind), isGap: kind == drag?.kind && !isLeaving, isSelected: kind == editor.selected)
						.frame(width: isLeaving ? 0 : nil)
						.opacity(isLeaving ? 0 : 1)
						.padding(.trailing, isLeaving ? 0 : metrics.gap)
				}
			}
			.padding(.trailing, -metrics.gap)

			colors.track.frame(width: 1, height: 42)
			neutralTile(0x8295B5FF)
		}
		.padding(.horizontal, DockPreviewMetrics.padding)
		.frame(height: DockPreviewMetrics.height)
		.background {
			ZStack {
				OuterShadow(radius: 22, blur: 26, y: 14, inset: 14)
				RoundedRectangle(cornerRadius: 22).fill(colors.dock)
				RoundedRectangle(cornerRadius: 22).strokeBorder(colors.edge)
			}
		}
		.foregroundStyle(colors.text)
		.animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: kinds)
		.animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: leaving)
	}

	/// An app or the Trash, which are always there.
	private func neutralTile(_ hex: UInt32) -> some View {
		RoundedRectangle(cornerRadius: 10).fill(Color(hex: hex)).frame(width: DockPreviewMetrics.appSide, height: DockPreviewMetrics.appSide).accessibilityHidden(true)
	}
}

private struct DockTile: View {
	let editor: BarEditor
	let kind: WidgetKind
	let width: Double
	/// The place where the dragged widget would land.
	let isGap: Bool
	let isSelected: Bool

	@Environment(\.settingsColors) private var colors

	var body: some View {
		let shape = RoundedRectangle(cornerRadius: 14)
		Button { editor.selected = isSelected ? nil : kind } label: {
			// Hidden, not left out: without its label the button would lose the drag.
			TileLabel(kind: kind)
				.opacity(isGap ? 0 : 1)
				.frame(width: width, height: DockPreviewMetrics.tileHeight)
				.background(isGap ? .clear : colors.tile, in: shape)
				.overlay {
					if isGap {
						shape.strokeBorder(colors.ring, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
					} else {
						shape.strokeBorder(isSelected ? colors.ring : colors.outline, lineWidth: isSelected ? 2 : 1)
					}
				}
				.contentShape(shape)
				.contentShape(.focusEffect, shape)
		}
		.buttonStyle(LiftStyle())
		.modifier(WidgetDragging(editor: editor, kind: kind, isFromDock: true))
		.accessibilityLabel(kind.title)
		.accessibilityAddTraits(isSelected ? .isSelected : [])
		.accessibilityHint("Shows buttons to move or remove it")
		.help(kind.title)
	}
}

// MARK: Dragging

private struct WidgetDragging: ViewModifier {
	private static let distance = 5.0

	let editor: BarEditor
	let kind: WidgetKind
	let isFromDock: Bool
	var isEnabled = true

	/// Also ends when macOS takes the gesture away.
	@GestureState private var isActive = false

	func body(content: Content) -> some View {
		content
			.highPriorityGesture(gesture, including: isEnabled ? .all : .subviews)
			.onChange(of: isActive) { if isActive { editor.begin() } else { editor.end() } }
			.grabCursor(isActive: editor.isDragging, canGrab: isEnabled)
	}

	private var gesture: some Gesture {
		DragGesture(minimumDistance: Self.distance, coordinateSpace: .named(BarPane.space))
			.updating($isActive) { _, isActive, _ in if !isActive { isActive = true } }
			.onChanged { editor.drag(kind, isFromDock: isFromDock, to: $0.location) }
			.onEnded { editor.drop(kind, isFromDock: isFromDock, at: $0.location) }
	}
}

private struct FloatingTile: View {
	let editor: BarEditor

	var body: some View {
		if let drag = editor.drag { AtPointer(editor: editor) { FloatingFace(kind: drag.kind, width: width(of: drag.kind)) }.opacity(drag.isLeaving ? 0.55 : 1) }
	}

	private func width(of kind: WidgetKind) -> Double { DockPreviewMetrics(editor.widgets.filter { $0 != kind } + [kind], in: editor.dockWidth).width(of: kind) }
}

/// The only view that follows the pointer. It moves what is in it without drawing it again.
private struct AtPointer<Content: View>: View {
	let editor: BarEditor
	@ViewBuilder let content: Content

	var body: some View { content.position(editor.pointer).allowsHitTesting(false).accessibilityHidden(true) }
}

private struct FloatingFace: View {
	let kind: WidgetKind
	let width: Double

	@Environment(\.settingsColors) private var colors

	var body: some View {
		let shape = RoundedRectangle(cornerRadius: 14)
		TileLabel(kind: kind)
			.foregroundStyle(colors.text)
			.frame(width: width, height: DockPreviewMetrics.tileHeight)
			.background(colors.tile, in: shape)
			.overlay { shape.stroke(colors.edge) }
			.compositingGroup()
			.shadow(color: colors.shadow, radius: 15, y: 16)
			.rotationEffect(.degrees(-2))
			.scaleEffect(1.06)
	}
}

private extension View {
	/// A hand over what can be dragged. Older versions of macOS keep the arrow.
	@ViewBuilder
	func grabCursor(isActive: Bool, canGrab: Bool) -> some View {
		if #available(macOS 15, *) { pointerStyle(isActive ? .grabActive : canGrab ? .grabIdle : nil) } else { self }
	}
}

private struct WidgetIcon: View {
	let kind: WidgetKind
	let side: Double

	var body: some View {
		Image(systemName: kind.symbol)
			.font(.system(size: side * 0.44, weight: .medium))
			.foregroundStyle(SettingsColors.onTint)
			.frame(width: side, height: side)
			.background(kind.tint, in: .rect(cornerRadius: side * 0.28))
			.accessibilityHidden(true)
	}
}

/// A widget's icon, and its name when it has the room.
private struct TileLabel: View {
	let kind: WidgetKind

	private var icon: some View { WidgetIcon(kind: kind, side: 30) }

	var body: some View {
		ViewThatFits(in: .horizontal) {
			HStack(spacing: 6) {
				icon

				Text(kind.title).text(12, .semibold).lineLimit(1).fixedSize()
			}
			.padding(.horizontal, 6)

			HStack(spacing: 5) {
				icon

				Text(kind.title).text(10, .semibold).lineLimit(1).fixedSize()
			}

			icon
		}
	}
}

// MARK: Cards

private struct WidgetCards: View {
	let editor: BarEditor
	let density: BarDensity

	var body: some View {
		VStack(spacing: BarDensity.cardGap) {
			ForEach([WidgetKind.allCases.prefix(5), WidgetKind.allCases.suffix(5)], id: \.self) { row in
				HStack(spacing: BarDensity.cardGap) { ForEach(row, id: \.self) { card($0) } }
			}
		}
		.accessibilityElement(children: .contain)
		.accessibilityLabel("All widgets")
	}

	private func card(_ kind: WidgetKind) -> some View {
		let bar = editor.bar
		let isOn = bar.widgets.contains(kind)
		let reason = isOn ? nil : BarWidgets.type(of: kind).unavailable ?? (bar.hasRoom(for: kind) ? nil : "Needs \(kind.spaces)")
		return Button { editor.toggle(kind) } label: { WidgetCard(kind: kind, isOn: isOn, reason: reason, density: density) }
			.buttonStyle(LiftStyle())
			.modifier(WidgetDragging(editor: editor, kind: kind, isFromDock: false, isEnabled: reason == nil))
			.disabled(reason != nil)
			.accessibilityLabel("\(kind.title). \(reason ?? kind.summary)")
			.accessibilityAddTraits(isOn ? .isSelected : [])
			.accessibilityHint(isOn ? "Removes it from the Dock" : "Adds it to the Dock")
	}
}

private struct WidgetCard: View {
	let kind: WidgetKind
	let isOn: Bool
	/// Why it can't be added.
	let reason: String?
	let density: BarDensity

	@Environment(\.settingsColors) private var colors

	var body: some View {
		VStack(alignment: .leading, spacing: 0) {
			WidgetIcon(kind: kind, side: density.isTight ? 30 : 36)

			Spacer(minLength: 0)

			Text(kind.title).text(13, .semibold)
			Text(reason ?? kind.note).text(12).foregroundStyle(colors.soft).minimumScaleFactor(0.8)
		}
		.lineLimit(1)
		.padding(density.isTight ? 10 : 12)
		.frame(maxWidth: .infinity, alignment: .leading)
		.frame(height: density.cardHeight)
		.overlay(alignment: .topTrailing) {
			if reason == nil { Image(systemName: isOn ? "checkmark" : "plus").font(.system(size: 12, weight: .semibold)).frame(width: 14, height: 14).padding(.top, 14).padding(.trailing, 12) }
		}
		.plate(isOn ? colors.picked : colors.card, radius: 17, ring: isOn ? 1 : 0)
		.opacity(reason == nil ? 1 : 0.6)
	}
}

private struct PreviewButtonStyle: ButtonStyle {
	func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

	private struct Face: View {
		let configuration: Configuration

		@Environment(\.settingsColors) private var colors
		@Environment(\.isEnabled) private var isEnabled

		var body: some View {
			configuration.label
				.text()
				.foregroundStyle(colors.text)
				.padding(.horizontal, 12)
				.frame(height: 30)
				.plate(colors.dock, radius: 9)
				.opacity(configuration.isPressed ? 0.8 : isEnabled ? 1 : 0.5)
		}
	}
}
