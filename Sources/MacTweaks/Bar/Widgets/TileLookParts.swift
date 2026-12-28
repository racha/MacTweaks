import AppKit
import MacTweaksCore
import SwiftUI

/// Colours and sizes of the dark tiles and cards. Shares are of the tile's height.
enum Look {
	static let dark = Color(red: 20 / 255, green: 20 / 255, blue: 22 / 255)
	static let orange = Color(red: 255 / 255, green: 154 / 255, blue: 31 / 255)
	static let green = Color(red: 48 / 255, green: 209 / 255, blue: 88 / 255)
	static let red = Color(red: 255 / 255, green: 69 / 255, blue: 58 / 255)
	static let blue = Color(red: 10 / 255, green: 132 / 255, blue: 255 / 255)
	static let yellow = Color(red: 255 / 255, green: 214 / 255, blue: 10 / 255)
	static let secondary = Color.white.opacity(0.55)
	static let control = Color.white.opacity(0.16)
	static let cardControl = Color.white.opacity(0.12)

	static let padding = 0.08
	static let button = 0.66
	static let ring = 0.84
	static let ringLine = 0.075
	static let pressedScale = 0.92
	/// On the tile and on grey buttons.
	static let hoverOpacity = 0.18
	static let fade = Animation.easeOut(duration: 0.12)

	private static let smallestText = 10.0
	private static let roomyHeight = 48.0
	/// How much brighter `hoverOpacity` makes a grey button.
	private static let hoverStep = 0.135
	/// Lighter colours get darker under the pointer, because white hardly shows on them.
	private static let lightestLift = 0.7

	/// Below this, a circle has no space for two lines of readable text.
	static func isRoomy(_ size: CGSize) -> Bool { size.height >= roomyHeight }
	static func font(_ share: Double, of size: CGSize, _ weight: Font.Weight = .bold) -> Font { .system(size: max(smallestText, size.height * share), weight: weight, design: .rounded) }
	static func title(_ size: CGSize) -> Font { .system(size: max(smallestText, size.height * 0.25), weight: .semibold) }
	static func detail(_ size: CGSize) -> Font { .system(size: max(smallestText, size.height * 0.2), weight: .medium) }

	/// Dark on light accents, white on the others.
	static func content(on color: Color) -> Color { brightness(of: color) > 0.5 ? dark : .white }

	/// What to lay over a coloured button under the pointer. The change is as strong on every colour.
	static func hover(on color: Color) -> (color: Color, opacity: Double) {
		let brightness = brightness(of: color)
		return brightness < lightestLift ? (.white, hoverStep / (1 - brightness)) : (.black, hoverStep / brightness)
	}

	private static func brightness(of color: Color) -> Double {
		guard let color = NSColor(color).usingColorSpace(.sRGB) else { return 0 }

		return 0.299 * color.redComponent + 0.587 * color.greenComponent + 0.114 * color.blueComponent
	}
}

/// Light under the pointer. Only its opacity fades: an animated place or size would lag behind the magnifying Dock.
/// `animation(_:value:)` would also animate a size that changes in the same update.
struct HoverLight<S: SwiftUI.Shape>: View {
	var color = Color.white
	let opacity: Double
	let shape: S

	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	var body: some View { shape.fill(color).animation(reduceMotion ? nil : Look.fade) { $0.opacity(opacity) } }
}

/// A round button on a tile, drawn where its `TileControl` takes clicks. Its parent must fill the tile.
struct LookTileButton<Label: View>: View {
	let control: TileControl
	let tint: Color
	let isMain: Bool
	@ViewBuilder let label: Label

	@Environment(\.hoveredControl) private var hovered
	@Environment(\.pressedControl) private var pressed
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	var body: some View {
		let (id, frame) = (control.id, control.frame)
		let hover = isMain ? Look.hover(on: tint) : (color: .white, opacity: Look.hoverOpacity)
		label
			.foregroundStyle(isMain ? Look.content(on: tint) : .white)
			.frame(width: frame.width, height: frame.height)
			.background { Circle().fill(isMain ? tint : Look.control).overlay { HoverLight(color: hover.color, opacity: hovered == id ? hover.opacity : 0, shape: Circle()) } }
			.scaleEffect(pressed == id && !reduceMotion ? Look.pressedScale : 1)
			.animation(reduceMotion ? nil : Look.fade, value: pressed == id)
			.position(x: frame.midX, y: frame.midY)
	}
}

/// A ring that fills up clockwise from the top.
struct LookRing<Content: View>: View {
	let share: Double
	let color: Color
	let diameter: Double
	let line: Double
	@ViewBuilder let content: Content

	var body: some View {
		content
			.frame(width: diameter, height: diameter)
			.background {
				ZStack {
					Circle().stroke(color.opacity(0.25), lineWidth: line)

					Circle().trim(from: 0, to: min(1, max(0, share))).stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90))
				}
				.padding(line / 2)
			}
	}
}

/// A symbol in a filled circle, for tiles that are one big button.
struct LookCircle: View {
	let symbol: String
	let diameter: Double
	let fill: Color

	var body: some View {
		Image(systemName: symbol)
			.font(.system(size: diameter * 0.46, weight: .semibold))
			.foregroundStyle(fill == Look.control ? .white : Look.content(on: fill))
			.frame(width: diameter, height: diameter)
			.background(fill, in: .circle)
	}
}

/// A level in a card.
struct LookBar: View {
	let share: Double
	let color: Color

	var body: some View {
		Capsule().fill(color.opacity(0.25))
			.overlay { GeometryReader { Capsule().fill(color).frame(width: max($0.size.height, $0.size.width * min(1, max(0, share)))) } }
			.frame(height: 8)
			.accessibilityHidden(true)
	}
}

struct LookCapsuleStyle: ButtonStyle {
	/// Fills the button. Nil for one that isn't the main action.
	var tint: Color?
	var isWide = false

	func makeBody(configuration: Configuration) -> some View { LookCapsule(configuration: configuration, tint: tint, isWide: isWide) }
}

private struct LookCapsule: View {
	let configuration: ButtonStyleConfiguration
	let tint: Color?
	let isWide: Bool

	@Environment(\.isEnabled) private var isEnabled
	@State private var isHovered = false

	var body: some View {
		configuration.label
			.font(.system(size: 12, weight: .semibold))
			.lineLimit(1)
			.foregroundStyle(tint.map(Look.content) ?? .white)
			.padding(.horizontal, isWide ? 4 : 14)
			.frame(maxWidth: isWide ? .infinity : nil)
			.frame(height: 28)
			.background { Capsule().fill(tint ?? Look.cardControl).overlay { Capsule().fill(.white.opacity(configuration.isPressed ? 0.25 : isHovered && isEnabled ? 0.12 : 0)) } }
			.opacity(isEnabled ? 1 : 0.4)
			.contentShape(.capsule)
			.onHover { isHovered = $0 }
	}
}

extension View {
	/// A text field in the shape of the cards' buttons.
	func lookField() -> some View { textFieldStyle(.plain).padding(.horizontal, 12).frame(height: 28).background(Look.cardControl, in: .capsule) }
}

/// The common frame of a card: a round icon beside the title, then the content.
struct LookCard<Content: View>: View {
	let kind: WidgetKind
	let tint: Color
	var width = 280.0
	@ViewBuilder let content: Content

	var body: some View {
		VStack(alignment: .leading, spacing: 12) {
			HStack(spacing: 8) {
				Image(systemName: kind.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(tint).frame(width: 28, height: 28).background(tint.opacity(0.2), in: .circle).accessibilityHidden(true)
				Text(kind.title).font(.system(size: 14, weight: .semibold)).accessibilityAddTraits(.isHeader)
			}

			content
		}
		.foregroundStyle(.white)
		.tint(tint)
		.padding(14)
		.frame(width: width, alignment: .leading)
	}
}

/// The one number a card is about.
struct LookValue: View {
	let text: String

	var body: some View { Text(text).font(.system(size: 32, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5) }
}

/// Small print in a card.
struct LookNote: View {
	let text: String
	var color = Look.secondary

	var body: some View { Text(text).font(.callout).foregroundStyle(color).fixedSize(horizontal: false, vertical: true) }
}
