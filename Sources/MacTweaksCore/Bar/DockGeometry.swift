import CoreGraphics

/// Where the Dock shows our tiles. Counted from the top left of the first display, y down, as Accessibility does.
public struct DockGeometry: Equatable, Sendable {
	/// One frame per widget tile. They grow while icons magnify.
	public var tileFrames: [CGRect]
	public var separator: CGRect
	public var display: CGRect
	/// How wide a tile is while it isn't magnified.
	public var restWidth: CGFloat
	/// The magnified icon size in the Dock's settings. Nil when icons don't magnify.
	public var magnifiedSize: CGFloat?

	/// Measured: a tile is wider than its icon by this.
	static let tileBorder = 4.0
	// ponytail: the height of the Dock's glass was only measured with icons that magnify to 65. Measure other sizes if widgets aren't in the middle there.
	private static let glassBorder = 13.0
	private static let glassBottom = 5.0
	/// Between the glass and the Dock's own divider.
	private static let dividerInset = 10.0
	/// A widget never comes closer to the edge of the glass than this.
	private static let widgetInset = 5.0
	private static let sideSpace = 3.0
	/// A widget is lower than a tile is wide by this.
	private static let heightDifference = 8.0
	private static let tolerance = 0.1

	public init(tileFrames: [CGRect], separator: CGRect, display: CGRect, restWidth: CGFloat, magnifiedSize: CGFloat?) {
		self.tileFrames = tileFrames
		self.separator = separator
		self.display = display
		self.restWidth = restWidth
		self.magnifiedSize = magnifiedSize
	}

	public func moved(by offset: CGFloat) -> DockGeometry {
		func moved(_ rect: CGRect) -> CGRect { rect.offsetBy(dx: 0, dy: offset) }
		var geometry = self
		(geometry.tileFrames, geometry.separator) = (tileFrames.map(moved), moved(separator))
		return geometry
	}

	/// The Dock's bar while it stands at its place, across the whole display. It has room for magnified icons and doesn't change with the pointer.
	public func glass(scale: CGFloat) -> CGRect {
		let height = (max(restWidth - Self.tileBorder, magnifiedSize ?? 0) + Self.glassBorder).aligned(to: scale)
		return CGRect(x: display.minX, y: display.maxY - Self.glassBottom - height, width: display.width, height: height)
	}

	/// Where a widget is drawn.
	public struct WidgetPlace: Equatable, Sendable {
		/// It is laid out once in this size, for a Dock without magnified icons.
		public var size: CGSize
		/// It grows by this as one piece, about its centre.
		public var growth: CGFloat
		public var center: CGPoint

		public var frame: CGRect {
			let (width, height) = (size.width * growth, size.height * growth)
			return CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
		}
	}

	/// In the middle of the glass, and as wide as its slot allows. In whole pixels only while nothing moves, because rounding a movement makes it shake. Nil without a slot.
	public func place(in slot: CGRect, tiles: Int, scale: CGFloat, isStill: Bool) -> WidgetPlace? {
		let rest = restWidth * CGFloat(tiles), glass = glass(scale: scale)
		guard !slot.isNull, rest > 2 * Self.sideSpace, restWidth > Self.heightDifference else { return nil }

		let inset = ((glass.height - (restWidth - Self.heightDifference)) / 2).aligned(to: scale)
		let size = CGSize(width: (rest - 2 * Self.sideSpace).aligned(to: scale), height: glass.height - 2 * inset)
		let growth = slot.width - rest < Self.tolerance ? 1 : max(1, min(slot.width / rest, (glass.height - 2 * Self.widgetInset) / size.height))
		let left = slot.midX - size.width / 2
		return WidgetPlace(size: size, growth: growth, center: CGPoint(x: (isStill && growth == 1 ? left.aligned(to: scale) : left) + size.width / 2, y: glass.midY))
	}

	/// The line right of the widgets, as high as the Dock's own divider. One column of pixels, because anything between two columns looks blurred.
	public func separatorLine(scale: CGFloat) -> CGRect {
		let glass = glass(scale: scale)
		return CGRect(x: (separator.midX * scale).rounded(.down) / scale, y: glass.minY + Self.dividerInset, width: 1 / scale, height: glass.height - 2 * Self.dividerInset)
	}

	/// The frames each widget covers, in order. A widget without enough tiles, before the Dock has caught up, is left out.
	public func frames(for widgets: [WidgetKind]) -> [CGRect] {
		var next = 0
		return widgets.map { kind in
			defer { next += kind.tiles }
			guard next + kind.tiles <= tileFrames.count else { return .null }

			return tileFrames[next..<next + kind.tiles].reduce(.null) { $0.union($1) }
		}
	}
}

extension CGFloat {
	/// To whole pixels.
	public func aligned(to scale: CGFloat) -> CGFloat { (self * scale).rounded() / scale }
}

public struct DockItem {
	public var subrole: String
	public var title: String

	public init(subrole: String, title: String) {
		self.subrole = subrole
		self.title = title
	}
}

public enum DockItems {
	private static let notInList: Set = ["AXTrashDockItem", "AXMinimizedWindowDockItem"]
	private static let filled: Set = ["AXApplicationDockItem", "AXFolderDockItem", "AXDocumentDockItem", "AXURLDockItem"]

	/// The Dock passes on neither our label nor our mark, so our tiles are found by their place among the items right of the divider.
	/// Empty when something with content is in one of those places, or when the list and the screen don't agree.
	public static func pick(_ ours: [Int], othersCount: Int, from items: [DockItem]) -> [Int] {
		let right = items.indices.filter { !notInList.contains(items[$0].subrole) }.suffix(othersCount)
		guard right.count == othersCount, ours.allSatisfy({ $0 < othersCount }) else { return [] }

		let picked = ours.map { right[right.startIndex + $0] }
		return picked.allSatisfy { items[$0].title.isEmpty && !filled.contains(items[$0].subrole) } ? picked : []
	}
}

/// Decides when to say that the Dock doesn't show our tiles. Stays with that until they are found, so a Dock that hides doesn't take the message along. Start a new one after a restart, an edit, or for other tiles.
public struct MissingTiles {
	/// A new Dock, or one whose items just changed, can be behind for a moment.
	private static let patience = 5.0

	public private(set) var areMissing = false
	private var since: Double?

	public init() {}

	/// Once for each look at a Dock on screen. A look that couldn't read any items says nothing about ours.
	public mutating func update(itemCount: Int, areFound: Bool, time: Double) {
		if areFound { return self = MissingTiles() }
		guard itemCount > 0 else { return interrupt() }

		let start = since ?? time
		since = start
		if time - start >= Self.patience { areMissing = true }
	}

	/// The Dock hid, so the wait starts again.
	public mutating func interrupt() { since = nil }
}

/// Works out how wide a tile is at rest, also when the Dock opens with the pointer already on our tiles.
public struct DockRestSize {
	/// When any of this changes, the Dock may show its tiles in another size.
	public struct Basis: Equatable {
		/// The icon size in the Dock's settings. A Dock that is too long for the display shows them smaller.
		public var iconSize: Double?
		public var itemCount: Int
		public var display: CGRect

		public init(iconSize: Double?, itemCount: Int, display: CGRect) {
			self.iconSize = iconSize
			self.itemCount = itemCount
			self.display = display
		}
	}

	private static let tolerance = 0.1

	private var basis: Basis?
	private var smallest: CGFloat?

	public init() {}

	/// Both the settings and what was seen can only be too large, so the smaller one is right. `isStill` is false while the tiles change, when new ones start out tiny.
	public mutating func update(_ tiles: [CGRect], isStill: Bool, basis: Basis) -> CGFloat {
		if basis != self.basis { (self.basis, smallest) = (basis, nil) }
		let seen = tiles.map(\.width).min() ?? 0
		if isStill, seen > 0, smallest.map({ seen < $0 - Self.tolerance }) ?? true { smallest = seen }

		let known = smallest ?? seen
		guard let iconSize = basis.iconSize else { return known }
		let set = iconSize + DockGeometry.tileBorder
		return set < known - Self.tolerance ? set : known
	}
}

/// Decides when the widgets are visible: only while the Dock stands at its place, never while it slides.
public struct DockReveal {
	public enum Phase: Equatable {
		/// The Dock is off the screen.
		case hidden
		/// It slides, or nobody knows yet where it will stop.
		case waiting
		case shown
	}

	/// The Dock slows down at the end, so from here on it is as good as there.
	private static let arrival = 4.0
	private static let departure = 1.0
	private static let tolerance = 0.05
	/// Two reads in the same frame of a slide are equal too, so with a known place it takes longer to believe in a new one.
	private static let settleTime = 0.05

	public private(set) var phase = Phase.hidden
	/// Between the tiles and the bottom of the display at rest. Kept while the Dock is hidden.
	private var gap: CGFloat?
	private var last: CGFloat?
	private var stillSince = 0.0

	public init() {}

	/// Where the tiles end when the Dock stands still.
	public func rest(onDisplayEndingAt displayBottom: CGFloat) -> CGFloat? { gap.map { displayBottom - $0 } }

	/// The bottom edge of the tiles, y down.
	public mutating func update(bottom: CGFloat, displayBottom: CGFloat, time: Double) {
		let previous = last
		last = bottom
		let isSame = previous.map { abs(bottom - $0) <= Self.tolerance } ?? false
		if !isSame { stillSince = time }

		if isSame, bottom <= displayBottom, gap == nil || time - stillSince >= Self.settleTime {
			(gap, phase) = (displayBottom - bottom, .shown)
			return
		}
		guard let rest = rest(onDisplayEndingAt: displayBottom) else { return phase = .waiting }

		let below = bottom - rest
		if phase == .shown {
			if below > Self.departure, let previous, bottom > previous + Self.tolerance { phase = .waiting }
		} else {
			let isComing = previous.map { bottom < $0 - Self.tolerance } ?? false
			phase = abs(below) <= Self.departure || isComing && abs(below) <= Self.arrival ? .shown : .waiting
		}
	}

	public mutating func hide() { (phase, last) = (.hidden, nil) }
}

/// Decides when a card closes because the pointer left.
public struct CardRule {
	/// Enough to cut a corner between the widget and its card.
	private static let grace = 0.12

	private var wasInside = false
	private var leftAt: Double?

	public init() {}

	/// The card, its widget and the space between them. y up.
	public static func contains(_ pointer: CGPoint, card: CGRect, widget: CGRect) -> Bool {
		func isIn(_ rect: CGRect) -> Bool { (rect.minX...rect.maxX).contains(pointer.x) && (rect.minY...rect.maxY).contains(pointer.y) }
		let (left, right) = (min(card.minX, widget.minX), max(card.maxX, widget.maxX))
		let between = CGRect(x: left, y: widget.maxY, width: right - left, height: max(0, card.minY - widget.maxY))
		// The edge the widget shares with the space above it belongs to the widget alone, or a neighbour's top edge would count too.
		return isIn(card) || isIn(widget) || pointer.y > widget.maxY && isIn(between)
	}

	/// `isBusy` is while a mouse button is down or a menu is open. A card opened from somewhere else stays until the pointer has been inside once.
	public mutating func shouldClose(isInside: Bool, isBusy: Bool, isDockHiding: Bool = false, time: Double) -> Bool {
		if isInside { (wasInside, leftAt) = (true, nil) }
		guard !isInside, !isBusy, wasInside else { return false }

		let start = leftAt ?? time
		leftAt = start
		return isDockHiding || time - start >= Self.grace
	}
}

public enum CardPlacement {
	private static let gap = 12.0
	private static let margin = 8.0

	/// Above the widget and inside `area`. y up, as AppKit does.
	public static func origin(for size: CGSize, above widget: CGRect, in area: CGRect) -> CGPoint {
		let x = max(area.minX + margin, min(widget.midX - size.width / 2, area.maxX - margin - size.width))
		let y = max(area.minY + margin, min(widget.maxY + gap, area.maxY - margin - size.height))
		return CGPoint(x: x.rounded(), y: y.rounded())
	}
}
