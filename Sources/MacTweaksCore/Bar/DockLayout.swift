/// Pure edits on `persistent-others`, the Dock's own list of the items right of its divider.
public enum DockLayout {
	public typealias Tile = [String: Any]

	/// Our tiles as the list has them.
	public struct Found: Equatable {
		/// Places in the list, the separator's last.
		public var indexes: [Int] = []
		/// Tiles for widgets, without the separator.
		public var widgetTiles = 0
		/// Side by side with the separator at the end, so widgets fit on them.
		public var isIntact = true

		public init() {}
	}

	static let label = "MacTweaks space"
	static let markKey = "mactweaks"
	static let firstGUID = 1_297_350_657

	private static let widgetType = "spacer-tile"
	private static let separatorType = "small-spacer-tile"

	/// Takes our tiles out, then puts `count` and the separator in front. Zero only takes them out.
	public static func reserve(_ count: Int, in others: [Tile]) -> [Tile] {
		let kept = others.filter { !isOurs($0) }
		guard count > 0 else { return kept }

		return (0..<count).map { tile(widgetType, $0) } + [tile(separatorType, count)] + kept
	}

	public static func reservedCount(in others: [Tile]) -> Int { find(in: others).widgetTiles }

	public static func find(in others: [Tile]) -> Found {
		var found = Found()
		found.indexes = others.indices.filter { isOurs(others[$0]) }
		guard let first = found.indexes.first, let last = found.indexes.last else { return found }

		let types = found.indexes.map { others[$0]["tile-type"] as? String }
		found.widgetTiles = types.filter { $0 == widgetType }.count
		found.isIntact = found.widgetTiles == types.count - 1 && types.last == separatorType && last - first == types.count - 1
		return found
	}

	/// Blank tiles without our mark: the person's own, or ours after the Dock dropped the marks.
	public static func unmarkedSpacers(in others: [Tile]) -> Int { others.filter { isSpacer($0) && !isOurs($0) }.count }

	private static func isSpacer(_ tile: Tile) -> Bool { [widgetType, separatorType].contains(tile["tile-type"] as? String) }

	/// Marked in four places, because nobody promises which of them the Dock keeps when it saves its settings. Any one is enough.
	private static func isOurs(_ tile: Tile) -> Bool {
		guard isSpacer(tile) else { return false }

		let data = tile["tile-data"] as? Tile
		if tile[markKey] as? Bool == true || data?[markKey] as? Bool == true || data?["file-label"] as? String == label { return true }
		return (tile["GUID"] as? Int).map { (firstGUID...firstGUID + BarConfig.maxTiles).contains($0) } ?? false
	}

	private static func tile(_ type: String, _ index: Int) -> Tile {
		["GUID": firstGUID + index, "tile-type": type, markKey: true, "tile-data": ["file-label": label, markKey: true] as Tile]
	}
}
