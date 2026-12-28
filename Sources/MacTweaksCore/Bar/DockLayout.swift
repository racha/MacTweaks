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
	/// A wide and a small blank tile side by side can be the person's own, so shorter sets are only told by their number.
	private static let shortestRun = 3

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

	/// The list with our marks back on tiles that lost them. `tiles` and `ownSpacers` are what the last edit left: ours with the separator, and the person's own blank ones.
	/// `ownAtFirst` is how many blank tiles the person had before Bar ever changed the Dock, when that is known.
	/// Only when no tile has a mark: a Dock that drops them drops them all, and with some left the unmarked ones are the person's.
	/// A blank tile that may be the person's is never marked. Where that can't be told, nothing is.
	public static func marked(_ others: [Tile], tiles: Int, ownSpacers: Int, ownAtFirst: Int? = nil) -> [Tile] {
		let blank = others.indices.filter { isSpacer(others[$0]) }
		guard tiles > 0, !others.contains(where: isOurs) else { return others }

		let types = others.map { $0["tile-type"] as? String }
		// Rows of wide tiles that end with a small one, as our sets do.
		let rows = others.indices.filter { types[$0] == separatorType }.compactMap { end in
			let wide = types[..<end].reversed().prefix { $0 == widgetType }.count
			return wide > 0 ? (end - wide)...end : nil
		}
		// Of a longer row only the last ones, so a blank tile of the person's in front stays theirs.
		let cut = rows.map { $0.count > tiles ? ($0.upperBound - tiles + 1)...$0.upperBound : $0 }

		var ours: [Int] = []
		// An edit that found no marks added a second set and counted the first as the person's own. Only the backup shows that those were not theirs.
		if let ownAtFirst, tiles >= shortestRun, ownSpacers - ownAtFirst >= tiles {
			// Rows of other lengths are older sets. Whole longer rows only when that explains every blank tile the person didn't have.
			let (whole, most) = (rows.filter { $0.count <= BarConfig.maxTiles + 1 }, blank.count - ownAtFirst)
			let sets = whole.count == rows.count && whole.reduce(0) { $0 + $1.count } == most ? whole : cut
			if sets.reduce(0, { $0 + $1.count }) <= most { ours = sets.flatMap { Array($0) } }
		} else if blank.count > ownSpacers {
			let exact = tiles >= shortestRun ? cut.filter { $0.count == tiles } : []
			// Two could be ours and the person's, and nothing says which.
			if exact.count == 1 { ours = Array(exact[0]) }
			// A set with a tile dragged out, when it is every blank tile there is and the person had none.
			if exact.isEmpty, ownSpacers == 0, rows.count == 1, rows[0].count == blank.count, blank.count <= tiles { ours = blank }
		}

		var list = others
		for index in ours { list[index][markKey] = true }
		return list
	}

	/// Without any blank tile, the person's own too. For tiles nobody can tell apart, and only when the person asks.
	public static func withoutSpacers(_ others: [Tile]) -> [Tile] { others.filter { !isSpacer($0) } }

	/// Whether removing every blank tile held after the Dock started again.
	public static func isCleared(_ others: [Tile]) -> Bool { !others.contains(where: isSpacer) }

	public enum EditOutcome { case done, changed, lostMarks }

	/// What a restart of the Dock made of an edit to `count` tiles. `list` is read through `marked`, and `ownSpacers` are the blank tiles the person had before the edit.
	/// More of those than before are ours without marks that couldn't be told, and a second set would be counted as the person's own from then on.
	public static func outcome(of list: [Tile], wanted count: Int, ownSpacers: Int) -> EditOutcome {
		let found = find(in: list)
		if found.widgetTiles == count, found.isIntact { return .done }
		return unmarkedSpacers(in: list) > ownSpacers ? .lostMarks : .changed
	}

	/// Whether this Dock drops our marks when it saves its list. `raw` is the list as saved, `list` the same through `marked`, `afterEdit` what our own restart just left.
	/// Seen when tiles are ours by the record alone, or when blank tiles without marks appeared right after we added marked ones.
	public static func strips(raw: [Tile], list: [Tile], afterEdit: EditOutcome? = nil) -> Bool {
		guard !raw.contains(where: isOurs) else { return false }
		return list.contains(where: isOurs) || afterEdit == .lostMarks
	}

	/// Whether blank tiles are there that may be ours without marks, so that nothing may be edited. `list` is read through `marked`.
	/// On a Dock that keeps marks only more blank tiles than the person had are in doubt. One that `strips` leaves nothing to count on: the person may have taken theirs out, so any blank tile that wasn't recognised may be ours.
	public static func hasLostMarks(in list: [Tile], tiles: Int, ownSpacers: Int, strips: Bool) -> Bool {
		guard find(in: list).indexes.count < tiles else { return false }
		return unmarkedSpacers(in: list) > (strips ? 0 : ownSpacers)
	}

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
