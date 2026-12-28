import AppKit
import MacTweaksCore
import SwiftUI

/// The colours of the settings window. In the transparent style they are layers over the blurred desktop.
struct SettingsColors {
	let window, sidebar, panel, pad, zone, off, chosenRow, card, field: Color
	let text, secondary, soft, symbol: Color
	/// Hairlines, and the light along a raised part's top edge.
	let line, edge: Color
	let ring, picked, track, key, keyBase, shadow, level: Color
	let warning, warningCard: Color
	/// The Dock preview: the desktop, its text, the Dock and a widget in it.
	let wall, wallText, dock, tile: Color

	/// Drawn round every control when macOS is set to increase contrast.
	var outline = Color.clear

	static let accent = Color(hex: 0x2F6FEDFF)
	/// Symbols and text on the accent and other tints. In pure white, symbols were drawn black after an update.
	static let onTint = Color(hex: 0xFEFEFEFF)

	static func of(_ style: AppStyle, _ scheme: ColorScheme) -> SettingsColors {
		if style == .flat { return scheme == .dark ? dark : light }
		return scheme == .dark ? clearDark : clearLight
	}

	private static let dark = SettingsColors(
		window: Color(hex: 0x16171BFF), sidebar: Color(hex: 0x1E1F25FF), panel: Color(hex: 0x1E1F25FF), pad: Color(hex: 0x24262DFF),
		zone: Color(hex: 0x33353EFF), off: Color(hex: 0x292B33FF), chosenRow: Color(hex: 0x34363FFF), card: Color(hex: 0x24262DFF), field: Color(hex: 0x2A2C34FF),
		text: Color(hex: 0xF4F4F6FF), secondary: Color(hex: 0xA9ABB5FF), soft: Color(hex: 0xC9CBD3FF), symbol: Color(hex: 0xF4F4F6FF),
		line: Color(hex: 0xFFFFFF14), edge: Color(hex: 0xFFFFFF1F),
		ring: Color(hex: 0x6BA3FFFF), picked: Color(hex: 0x254480FF), track: Color(hex: 0x4A4D58FF), key: Color(hex: 0x3B3E48FF),
		keyBase: Color(hex: 0x0B0C0EFF), shadow: Color(hex: 0x000000B3), level: Color(hex: 0xFFFFFF1C),
		warning: Color(hex: 0xFFB454FF), warningCard: Color(hex: 0x3A2D1AFF),
		wall: Color(hex: 0x24344FFF), wallText: Color(hex: 0xD3DDF0FF), dock: Color(hex: 0x12161FD9), tile: Color(hex: 0x2B303BFF)
	)

	private static let light = SettingsColors(
		window: .white, sidebar: Color(hex: 0xF1F2F5FF), panel: Color(hex: 0xF4F5F8FF), pad: Color(hex: 0xE6E8EDFF),
		zone: .white, off: Color(hex: 0xDCDFE6FF), chosenRow: Color(hex: 0xDDE0E7FF), card: Color(hex: 0xF1F2F5FF), field: .white,
		text: Color(hex: 0x17181CFF), secondary: Color(hex: 0x5D606BFF), soft: Color(hex: 0x3E414BFF), symbol: Color(hex: 0x17181CFF),
		line: Color(hex: 0x00000014), edge: Color(hex: 0xFFFFFFB3),
		ring: Color(hex: 0x2F6FEDFF), picked: Color(hex: 0xD5E3FFFF), track: Color(hex: 0xB9BDC8FF), key: .white,
		keyBase: Color(hex: 0xAEB3BFFF), shadow: Color(hex: 0x2A324540), level: Color(hex: 0x2F6FED24),
		warning: Color(hex: 0x8F5200FF), warningCard: Color(hex: 0xFFEFD6FF),
		wall: Color(hex: 0x9DB6DCFF), wallText: Color(hex: 0x14233DFF), dock: Color(hex: 0xF5F7FBE6), tile: .white
	)

	private static let clearDark = SettingsColors(
		window: Color(hex: 0x16171BA6), sidebar: Color(hex: 0x0E0F1380), panel: Color(hex: 0xFFFFFF12), pad: Color(hex: 0xFFFFFF14),
		zone: Color(hex: 0xFFFFFF1F), off: Color(hex: 0xFFFFFF0D), chosenRow: Color(hex: 0xFFFFFF26), card: Color(hex: 0xFFFFFF14), field: Color(hex: 0xFFFFFF1A),
		text: dark.text, secondary: Color(hex: 0xCFD1DAFF), soft: Color(hex: 0xE1E3EAFF), symbol: dark.symbol,
		line: dark.line, edge: dark.edge,
		ring: dark.ring, picked: Color(hex: 0x2F6FED8C), track: Color(hex: 0xFFFFFF47), key: Color(hex: 0xFFFFFF2E),
		keyBase: dark.keyBase, shadow: Color(hex: 0x00000059), level: dark.level,
		warning: dark.warning, warningCard: dark.warningCard,
		wall: dark.wall, wallText: dark.wallText, dock: dark.dock, tile: dark.tile
	)

	private static let clearLight = SettingsColors(
		window: Color(hex: 0xEDEFF3B8), sidebar: Color(hex: 0xFFFFFF33), panel: Color(hex: 0xFFFFFF66), pad: Color(hex: 0xFFFFFF59),
		zone: Color(hex: 0xFFFFFF99), off: Color(hex: 0xFFFFFF33), chosenRow: Color(hex: 0xFFFFFFA6), card: Color(hex: 0xFFFFFF66), field: Color(hex: 0xFFFFFF99),
		text: light.text, secondary: Color(hex: 0x3E414BFF), soft: Color(hex: 0x2A2D35FF), symbol: light.symbol,
		line: Color(hex: 0x0000001F), edge: light.edge,
		ring: Color(hex: 0x1F5CD6FF), picked: Color(hex: 0x2F6FED4D), track: Color(hex: 0x00000047), key: Color(hex: 0xFFFFFFCC),
		keyBase: Color(hex: 0x0000004D), shadow: light.shadow, level: light.level,
		warning: light.warning, warningCard: light.warningCard,
		wall: light.wall, wallText: light.wallText, dock: light.dock, tile: light.tile
	)
}

extension Color {
	/// Red, green, blue and opacity, two digits each.
	init(hex: UInt32) {
		func part(_ shift: UInt32) -> Double { Double(hex >> shift & 0xFF) / 255 }
		self.init(.sRGB, red: part(24), green: part(16), blue: part(8), opacity: part(0))
	}
}

private struct SettingsColorsKey: EnvironmentKey { static let defaultValue = SettingsColors.of(.flat, .light) }

extension EnvironmentValues {
	var settingsColors: SettingsColors {
		get { self[SettingsColorsKey.self] }
		set { self[SettingsColorsKey.self] = newValue }
	}
}

private struct SheetTheme: ViewModifier {
	@Environment(\.colorScheme) private var scheme

	func body(content: Content) -> some View { content.scrollContentBackground(.hidden).background(SettingsColors.of(.flat, scheme).window).settingsTheme(.flat) }
}

private struct SettingsTheme: ViewModifier {
	let style: AppStyle

	@Environment(\.colorScheme) private var scheme
	@Environment(\.colorSchemeContrast) private var contrast

	func body(content: Content) -> some View {
		var colors = SettingsColors.of(style, scheme)
		if contrast == .increased { colors.outline = colors.secondary }
		return content.foregroundStyle(colors.text).tint(SettingsColors.accent).environment(\.settingsColors, colors)
	}
}

extension View {
	/// Gives a window or sheet the colours of the settings.
	func settingsTheme(_ style: AppStyle) -> some View { modifier(SettingsTheme(style: style)) }

	/// The window's colours for a sheet, which is always flat to stay readable above the window.
	func sheetTheme() -> some View { modifier(SheetTheme()) }

	/// System text with lines 1.4 times as high as the type, as in the design.
	func text(_ size: Double = 13, _ weight: Font.Weight = .regular) -> some View {
		let extra = size * 1.4 - (size * 1.2).rounded(.up)
		return font(.system(size: size, weight: weight)).lineSpacing(extra).padding(.vertical, extra / 2)
	}

	/// The face of a raised part: its colour, a light top edge and, while it is chosen, a ring.
	func plate(_ fill: Color, radius: Double, ring: Double = 0) -> some View { modifier(Plate(fill: fill, radius: radius, ring: ring)) }

	/// A 34 point high box for a value.
	func fieldBox() -> some View { modifier(FieldBox()) }

	/// Focus by Tab even when macOS keeps it from buttons, with a ring only while the keyboard is used.
	func keyboardFocus(radius: Double) -> some View { modifier(KeyboardFocus(radius: radius)) }

	/// The box around a text field, which has no focus ring of its own there.
	func settingsField() -> some View { modifier(SettingsField()) }
}

private struct Plate: ViewModifier {
	let fill: Color
	let radius: Double
	let ring: Double

	@Environment(\.settingsColors) private var colors

	func body(content: Content) -> some View {
		let shape = RoundedRectangle(cornerRadius: radius)
		content
			.background { shape.fill(fill) }
			.overlay {
				Group {
					if ring > 0 { shape.strokeBorder(colors.ring, lineWidth: ring) } else { Crescent(radius: radius).fill(colors.edge) }
					shape.strokeBorder(colors.outline)
				}
				.allowsHitTesting(false)
			}
			.contentShape(shape)
			.contentShape(.focusEffect, shape)
	}
}

/// What is left of a rounded rectangle when the same one, moved down, covers it: a line along its top edge, or with `isBelow` under its bottom edge.
struct Crescent: SwiftUI.Shape {
	let radius: Double
	var offset = 1.0
	var isBelow = false

	func path(in rect: CGRect) -> Path {
		let face = RoundedRectangle(cornerRadius: radius).path(in: rect)
		let moved = face.offsetBy(dx: 0, dy: offset)
		return isBelow ? moved.subtracting(face) : face.subtracting(moved)
	}
}

/// A shadow only outside the shape, so it doesn't darken a see-through one.
struct OuterShadow: View {
	let radius: Double
	let blur: Double
	let y: Double
	/// How much smaller than the shape the shadow is on each side.
	let inset: Double

	@Environment(\.settingsColors) private var colors

	var body: some View {
		let shape = RoundedRectangle(cornerRadius: radius)
		shape.inset(by: inset)
			.shadow(color: colors.shadow, radius: blur / 2, y: y)
			.mask {
				Rectangle().padding(-(blur + y)).overlay { shape.blendMode(.destinationOut) }.compositingGroup()
			}
			.allowsHitTesting(false)
			.accessibilityHidden(true)
	}
}

private struct KeyboardFocus: ViewModifier {
	let radius: Double

	@State private var isClicked = false
	@FocusState private var isFocused: Bool

	func body(content: Content) -> some View {
		content
			.contentShape(.focusEffect, .rect(cornerRadius: radius))
			.focusable(interactions: .edit)
			.focused($isFocused)
			.focusEffectDisabled(isClicked)
			.onChange(of: isFocused) { isClicked = isFocused && [.leftMouseDown, .leftMouseUp].contains(NSApp.currentEvent?.type) }
			.onKeyPress { _ in
				isClicked = false
				return .ignored
			}
	}
}

private struct FieldBox: ViewModifier {
	@Environment(\.settingsColors) private var colors

	func body(content: Content) -> some View {
		let shape = RoundedRectangle(cornerRadius: 9)
		content
			.padding(.horizontal, 10)
			.frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
			.background { shape.fill(colors.field) }
			.overlay {
				ZStack {
					shape.strokeBorder(colors.line)
					shape.strokeBorder(colors.outline)
				}
				.allowsHitTesting(false)
			}
			.contentShape(shape)
			.contentShape(.focusEffect, shape)
	}
}

private struct SettingsField: ViewModifier {
	@FocusState private var isFocused: Bool
	@Environment(\.settingsColors) private var colors

	func body(content: Content) -> some View {
		content.textFieldStyle(.plain).font(.system(size: 13)).focused($isFocused).fieldBox()
			.overlay { if isFocused { RoundedRectangle(cornerRadius: 9).strokeBorder(colors.ring, lineWidth: 2).allowsHitTesting(false) } }
	}
}

// MARK: Buttons

/// A raised part that gets a little brighter under the pointer.
struct LiftStyle: ButtonStyle {
	func makeBody(configuration: Configuration) -> some View { configuration.label.modifier(Lift(isPressed: configuration.isPressed)) }
}

private struct Lift: ViewModifier {
	let isPressed: Bool

	@State private var isHovered = false
	@Environment(\.isEnabled) private var isEnabled

	func body(content: Content) -> some View {
		content.brightness(!isEnabled ? 0 : isPressed ? -0.03 : isHovered ? 0.03 : 0).onHover { isHovered = $0 }
	}
}

/// A flat row that gets a background under the pointer.
struct RowStyle: ButtonStyle {
	var radius = 8.0
	/// The background of a chosen row or a field.
	var fill = Color.clear

	func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, radius: radius, fill: fill) }

	private struct Face: View {
		let configuration: Configuration
		let radius: Double
		let fill: Color

		@State private var isHovered = false
		@Environment(\.isEnabled) private var isEnabled
		@Environment(\.settingsColors) private var colors

		var body: some View {
			let shape = RoundedRectangle(cornerRadius: radius)
			configuration.label
				.background { shape.fill(isEnabled && (isHovered || configuration.isPressed) ? colors.chosenRow : fill) }
				.opacity(isEnabled ? 1 : 0.35)
				.contentShape(shape)
				.contentShape(.focusEffect, shape)
				.onHover { isHovered = $0 }
		}
	}
}

/// The main button of a banner or a list.
struct AccentStyle: ButtonStyle {
	var height = 32.0
	var radius = 9.0
	var isWide = false

	func makeBody(configuration: Configuration) -> some View {
		configuration.label
			.text(13, .semibold)
			.lineLimit(1)
			.foregroundStyle(SettingsColors.onTint)
			.padding(.horizontal, 14)
			.frame(maxWidth: isWide ? .infinity : nil)
			.frame(height: height)
			.background(SettingsColors.accent, in: .rect(cornerRadius: radius))
			.modifier(Lift(isPressed: configuration.isPressed))
			.contentShape(.rect(cornerRadius: radius))
			.contentShape(.focusEffect, .rect(cornerRadius: radius))
	}
}

struct IconButton: View {
	let title: String
	let symbol: String
	let action: () -> Void

	var body: some View {
		Button(action: action) { IconLabel(symbol: symbol) }
			.buttonStyle(RowStyle())
			.accessibilityLabel(title)
			.help(title)
	}
}

struct IconLabel: View {
	let symbol: String
	var size = 13.0
	var width = 30.0

	@Environment(\.settingsColors) private var colors

	var body: some View {
		Image(systemName: symbol).font(.system(size: size, weight: .medium)).foregroundStyle(colors.soft).frame(width: width, height: 28).contentShape(.rect)
	}
}

/// A symbol in the middle of a fixed place, so rows line up whatever its shape is.
struct RowSymbol: View {
	let name: String
	var size = 13.0
	var side = 17.0

	@Environment(\.settingsColors) private var colors

	var body: some View {
		// A few symbols are much wider than the others.
		ViewThatFits(in: .horizontal) {
			image(size)
			image(size * 0.8)
		}
		.foregroundStyle(colors.symbol)
		.frame(width: side + 2, height: side)
		.padding(.horizontal, -1)
		.accessibilityHidden(true)
	}

	private func image(_ size: Double) -> some View { Image(systemName: name).font(.system(size: size, weight: .medium)) }
}

// MARK: Values

struct SettingsSwitchStyle: ToggleStyle {
	func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

	private struct Face: View {
		let configuration: Configuration

		@Environment(\.settingsColors) private var colors
		@Environment(\.accessibilityReduceMotion) private var reduceMotion
		@Environment(\.isEnabled) private var isEnabled

		var body: some View {
			Button { configuration.isOn.toggle() } label: {
				Capsule()
					.fill(configuration.isOn ? SettingsColors.accent : colors.track)
					.overlay(alignment: configuration.isOn ? .trailing : .leading) {
						Capsule().fill(.white).frame(width: 22, height: 18).shadow(color: .black.opacity(0.25), radius: 1, y: 1).padding(2)
					}
					.overlay { Capsule().strokeBorder(colors.outline) }
					.frame(width: 38, height: 22)
					.animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isOn)
			}
			.buttonStyle(LiftStyle())
			.opacity(isEnabled ? 1 : 0.35)
			.contentShape(.focusEffect, .capsule)
			.accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch) }
		}
	}
}

/// A few choices side by side.
struct Segments<Value: Hashable>: View {
	let title: String
	let options: [(value: Value, name: String)]
	@Binding var selection: Value

	@Environment(\.settingsColors) private var colors

	var body: some View {
		HStack(spacing: 0) {
			ForEach(options, id: \.value) { option in
				let isChosen = option.value == selection
				Button { selection = option.value } label: {
					Text(option.name)
						.text(13, isChosen ? .semibold : .regular)
						.lineLimit(1)
						.frame(maxWidth: .infinity, minHeight: 28)
						.background(isChosen ? colors.key : .clear, in: .rect(cornerRadius: 8))
						.overlay { if isChosen { RoundedRectangle(cornerRadius: 8).strokeBorder(colors.outline) } }
						.contentShape(.rect(cornerRadius: 8))
						.contentShape(.focusEffect, .rect(cornerRadius: 8))
				}
				.buttonStyle(LiftStyle())
				.accessibilityAddTraits(isChosen ? .isSelected : [])
			}
		}
		.padding(2)
		.background(colors.off, in: .rect(cornerRadius: 10))
		.overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(colors.outline).allowsHitTesting(false) }
		.accessibilityElement(children: .contain)
		.accessibilityLabel(title)
	}
}

/// AppKit's slider with the design's bar and knob. SwiftUI's can't be drawn differently and shows a mark for every step.
struct SettingsSlider: NSViewRepresentable {
	let title: String
	/// What VoiceOver says for the value.
	let spoken: String
	let range: ClosedRange<Double>
	let step: Double
	@Binding var value: Double

	@Environment(\.colorSchemeContrast) private var contrast
	@Environment(\.settingsColors) private var colors

	func makeCoordinator() -> Coordinator { Coordinator() }

	func makeNSView(context: Context) -> NSSlider {
		let slider = NSSlider()
		slider.cell = Cell()
		(slider.minValue, slider.maxValue) = (range.lowerBound, range.upperBound)
		slider.numberOfTickMarks = Int(((range.upperBound - range.lowerBound) / step).rounded()) + 1
		slider.allowsTickMarkValuesOnly = true
		slider.isContinuous = true
		slider.target = context.coordinator
		slider.action = #selector(Coordinator.changed)
		// VoiceOver reads the cell, not the control.
		slider.cell?.setAccessibilityLabel(title)
		return slider
	}

	func updateNSView(_ slider: NSSlider, context: Context) {
		context.coordinator.change = { if $0 != value { value = $0 } }
		if slider.doubleValue != value { slider.doubleValue = value }
		if let cell = slider.cell as? Cell { (cell.hasOutline, cell.track) = (contrast == .increased, NSColor(colors.track)) }
		slider.cell?.setAccessibilityValueDescription(spoken)
	}

	func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSSlider, context: Context) -> CGSize? { CGSize(width: proposal.width ?? 100, height: Cell.knob) }

	@MainActor
	final class Coordinator: NSObject {
		var change: (Double) -> Void = { _ in }

		@objc func changed(_ slider: NSSlider) { change(slider.doubleValue) }
	}

	private final class Cell: NSSliderCell {
		static let knob = 16.0
		private static let barHeight = 8.0

		var track = NSColor.clear { didSet { if track != oldValue { controlView?.needsDisplay = true } } }
		var hasOutline = false { didSet { controlView?.needsDisplay = true } }

		override var knobThickness: CGFloat { Self.knob }

		override func barRect(flipped: Bool) -> NSRect {
			let bounds = controlView?.bounds ?? .zero
			return NSRect(x: 0, y: bounds.midY - Self.barHeight / 2, width: bounds.width, height: Self.barHeight)
		}

		override func knobRect(flipped: Bool) -> NSRect {
			let bounds = controlView?.bounds ?? .zero
			let position = (doubleValue - minValue) / (maxValue - minValue)
			return NSRect(x: position * (bounds.width - Self.knob), y: bounds.midY - Self.knob / 2, width: Self.knob, height: Self.knob)
		}

		override func drawBar(inside rect: NSRect, flipped: Bool) {
			let accent = NSColor(SettingsColors.accent)
			let bar = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: rect.height / 2, yRadius: rect.height / 2)
			track.setFill()
			bar.fill()
			if hasOutline {
				NSColor(white: 0.5, alpha: 1).setStroke()
				bar.stroke()
			}

			NSGraphicsContext.saveGraphicsState()
			NSRect(x: rect.minX, y: rect.minY, width: knobRect(flipped: flipped).midX, height: rect.height).clip()
			accent.setFill()
			NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
			NSGraphicsContext.restoreGraphicsState()
		}

		override func drawKnob(_ rect: NSRect) {
			let knob = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
			NSColor(SettingsColors.accent).setFill()
			knob.fill()
			guard hasOutline else { return }

			NSColor.white.setStroke()
			knob.stroke()
		}

		override func drawTickMarks() {}
	}
}

/// A small title above a control.
struct FieldLabel: View {
	let title: String

	@Environment(\.settingsColors) private var colors

	var body: some View { Text(title).text(12).foregroundStyle(colors.secondary) }
}

/// Puts the label above its content, because the inspector is narrow.
struct StackedLabelStyle: LabeledContentStyle {
	func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

	private struct Face: View {
		let configuration: Configuration

		@Environment(\.settingsColors) private var colors

		var body: some View {
			VStack(alignment: .leading, spacing: 6) {
				configuration.label.text(12).foregroundStyle(colors.secondary)
				configuration.content
			}
			.frame(maxWidth: .infinity, alignment: .leading)
		}
	}
}

// MARK: Window parts

/// Says what doesn't work, or what to know, above the content of a page.
struct Banner<Action: View>: View {
	let title: String
	let message: String
	/// Without the warning colours, for something that is no problem.
	var isNeutral = false
	@ViewBuilder let action: Action

	@Environment(\.settingsColors) private var colors

	var body: some View {
		HStack(spacing: 12) {
			Image(systemName: isNeutral ? "info.circle" : "exclamationmark.triangle")
				.font(.system(size: 18, weight: .medium))
				.foregroundStyle(isNeutral ? colors.secondary : colors.warning)
				.frame(width: 22)
				.accessibilityHidden(true)

			VStack(alignment: .leading, spacing: 0) {
				Text(title).text(13, .semibold)
				Text(message).text().foregroundStyle(colors.soft).fixedSize(horizontal: false, vertical: true)
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			.accessibilityElement(children: .combine)

			action.buttonStyle(AccentStyle()).fixedSize()
		}
		.padding(.vertical, 8)
		.padding(.leading, 16)
		.padding(.trailing, 10)
		.frame(minHeight: 54)
		.background(isNeutral ? colors.card : colors.warningCard, in: .rect(cornerRadius: 16))
		.overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(colors.outline).allowsHitTesting(false) }
		.padding(.top, 14)
		.padding(.leading, 24)
		.padding(.trailing, 20)
	}
}

/// In place of the Accessibility banner, because a permission given to a temporary place would be lost.
struct MoveBanner: View {
	var body: some View {
		Banner(title: "Move MacTweaks to Applications", message: "macOS opened this copy from a temporary place. Quit MacTweaks, move it to your Applications folder in Finder and open it again.") {}
	}
}

/// Moves the window like its title bar does.
struct WindowDragArea: NSViewRepresentable {
	func makeNSView(context: Context) -> Area { Area() }

	func updateNSView(_ area: Area, context: Context) {}

	final class Area: NSView {
		// AppKit would move the window itself and leave out the double click.
		override var mouseDownCanMoveWindow: Bool { false }

		override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

		override func mouseDown(with event: NSEvent) {
			guard event.clickCount == 2 else {
				window?.performDrag(with: event)
				return
			}

			switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
			case "Minimize": window?.performMiniaturize(nil)
			case "None": break
			default: window?.performZoom(nil)
			}
		}
	}
}
