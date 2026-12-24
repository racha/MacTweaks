import MacTweaksCore
import SwiftUI

/// The colours of the Bar. Tiles and cards are dark in every appearance.
enum WidgetPalette {
	static let background = Color(red: 20 / 255, green: 20 / 255, blue: 22 / 255)
	static let border = Color.white.opacity(0.08)
	static let secondary = Color.white.opacity(0.55)
	static let button = Color.white.opacity(0.16)
	static let hoveredButton = Color.white.opacity(0.26)
	static let track = Color.white.opacity(0.12)
}

extension View {
	/// What tiles and cards lie on.
	func darkSurface(cornerRadius: CGFloat) -> some View { modifier(DarkSurface(cornerRadius: cornerRadius)) }
}

private struct DarkSurface: ViewModifier {
	let cornerRadius: CGFloat

	@Environment(\.colorSchemeContrast) private var contrast

	func body(content: Content) -> some View {
		let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

		content
			.background(WidgetPalette.background)
			.clipShape(shape)
			.overlay { shape.strokeBorder(contrast == .increased ? WidgetPalette.secondary : WidgetPalette.border, lineWidth: 1).allowsHitTesting(false) }
			.environment(\.colorScheme, .dark)
	}
}

/// Sizes that follow the Dock's icons.
enum TileText {
	/// Smaller text can't be read on the Dock.
	private static let minimum = 10.0
	private static let twoLineHeight = 32.0

	static func small(_ size: CGSize) -> Font { .system(size: max(minimum, size.height * 0.2)) }
	static func large(_ size: CGSize) -> Font { .system(size: max(minimum, size.height * 0.25), weight: .semibold) }
	static func hasTwoLines(_ size: CGSize) -> Bool { size.height >= twoLineHeight }
}
