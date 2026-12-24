import MacTweaksCore
import SwiftUI

/// One widget. Its tile sits right on the Dock, its card opens above it when held. Both lie on a dark surface, whatever the system's appearance.
/// Views read `\.tileSize` for the space on the Dock, which changes while icons magnify.
@MainActor
protocol BarWidget: AnyObject {
	/// Why this Mac can't have the widget. Nil when it can.
	static var unavailable: String? { get }

	var kind: WidgetKind { get }
	/// What VoiceOver says after the name, such as "80 percent".
	var value: String { get }
	/// A click opens the card and doesn't call `click`.
	var clickOpensCard: Bool { get }
	/// Only a card with a text field takes the keyboard from the app in front.
	var cardTakesKeyboard: Bool { get }
	var tile: AnyView { get }
	var card: AnyView { get }

	/// `folder` is for files the widget saves.
	init(folder: URL)

	/// Sources run between these two: while the Dock or the card is visible, or all the time with `WidgetKind.runsHidden`.
	/// `stop` also comes before the widget is removed and before MacTweaks quits.
	func start()
	func stop()
	func click()
	/// Buttons on the tile, for its current size. A click outside of them counts for the whole widget.
	func controls(in size: CGSize) -> [TileControl]
}

/// The tile draws its buttons in these frames, and the panel sends clicks there.
struct TileControl: Identifiable {
	let id: String
	/// For VoiceOver and the tooltip.
	let title: String
	/// Counted from the tile's top left.
	let frame: CGRect
	var isEnabled = true
	/// Opens the widget's card after `action`.
	var opensCard = false
	var action: @MainActor () -> Void = {}
}

extension BarWidget {
	static var unavailable: String? { nil }
	var value: String { "" }
	var clickOpensCard: Bool { false }
	var cardTakesKeyboard: Bool { false }

	func start() {}
	func stop() {}
	func click() {}
	func controls(in size: CGSize) -> [TileControl] { [] }
}

private struct HoveredControlKey: EnvironmentKey { static let defaultValue: String? = nil }
private struct PressedControlKey: EnvironmentKey { static let defaultValue: String? = nil }
private struct TileSizeKey: EnvironmentKey { static let defaultValue = CGSize(width: 60, height: 58) }

extension EnvironmentValues {
	/// What the widget draws on, without the space around it. Each more Dock tile makes it wider.
	var tileSize: CGSize {
		get { self[TileSizeKey.self] }
		set { self[TileSizeKey.self] = newValue }
	}

	/// The `TileControl` under the pointer.
	var hoveredControl: String? {
		get { self[HoveredControlKey.self] }
		set { self[HoveredControlKey.self] = newValue }
	}

	/// The `TileControl` the mouse is down on.
	var pressedControl: String? {
		get { self[PressedControlKey.self] }
		set { self[PressedControlKey.self] = newValue }
	}
}
