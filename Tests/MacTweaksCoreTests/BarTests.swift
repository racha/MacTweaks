import XCTest
@testable import MacTweaksCore

final class BarTests: XCTestCase {
	private let folder: DockLayout.Tile = ["GUID": 2_928_138_693, "tile-type": "directory-tile", "tile-data": ["file-label": "Downloads", "file-mod-date": 1] as DockLayout.Tile]
	private let userSpacer: DockLayout.Tile = ["GUID": 42, "tile-type": "spacer-tile", "tile-data": ["file-label": ""]]
	private let smallUserSpacer: DockLayout.Tile = ["GUID": 43, "tile-type": "small-spacer-tile", "tile-data": [:] as DockLayout.Tile]
	private var samples: [[DockLayout.Tile]] { [[], [folder], [userSpacer, folder, smallUserSpacer, userSpacer]] }

	private func assertSame(_ a: [DockLayout.Tile], _ b: [DockLayout.Tile], line: UInt = #line) { XCTAssertEqual(a as NSArray, b as NSArray, line: line) }

	// MARK: Changes that wait

	func testChangesWaitUntilApplied() {
		let applied = BarConfig(enabled: true, widgets: [.timer, .note])
		var edit = BarEdit(applied: applied)
		edit.change(to: [.note, .timer, .sound])
		XCTAssertEqual(edit.applied, applied)
		XCTAssertEqual(edit.shown.widgets, [.note, .timer, .sound])
		XCTAssertEqual(edit.shown.usedTiles, 5)

		edit.change(to: [.timer, .note])
		XCTAssertNil(edit.draft)

		edit.change(to: [])
		XCTAssertEqual(edit.draft, [])
		edit.discard()
		XCTAssertEqual(edit, BarEdit(applied: applied))

		edit.change(to: [.sound])
		edit.apply()
		XCTAssertEqual(edit, BarEdit(applied: BarConfig(enabled: true, widgets: [.sound])))
	}

	func testChangesDontWaitWhileBarIsOff() {
		var edit = BarEdit(applied: BarConfig(widgets: [.timer]))
		edit.change(to: [.timer, .note])
		XCTAssertEqual(edit, BarEdit(applied: BarConfig(widgets: [.timer, .note])))
	}

	func testTheSwitchTakesWaitingChangesAlong() {
		for isEnabled in [false, true] {
			var edit = BarEdit(applied: BarConfig(enabled: true, widgets: [.timer]), draft: [.note])
			edit.setEnabled(isEnabled)
			XCTAssertEqual(edit, BarEdit(applied: BarConfig(enabled: isEnabled, widgets: [.note])))
		}
	}

	func testRemovingInTheDockAlsoLeavesTheDraft() {
		let applied = BarConfig(enabled: true, widgets: [.timer, .note])
		var edit = BarEdit(applied: applied, draft: [.note, .sound, .timer])
		edit.remove(.timer)
		XCTAssertEqual(edit, BarEdit(applied: BarConfig(enabled: true, widgets: [.note]), draft: [.note, .sound]))

		edit = BarEdit(applied: applied, draft: [.note])
		edit.remove(.timer)
		XCTAssertNil(edit.draft)
	}

	// MARK: Config

	func testMissingOrInvalidBarKeepsEverythingElse() throws {
		let saved = Config(enabled: false, haptics: false, style: .flat, bar: BarConfig(enabled: true, widgets: [.note]))
		func load(bar: Any?) throws -> Config {
			var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as? [String: Any])
			json["bar"] = bar
			return try JSONDecoder().decode(Config.self, from: JSONSerialization.data(withJSONObject: json))
		}
		let defaults = BarConfig()
		XCTAssertFalse(defaults.enabled)
		let cases: [(Any?, BarConfig)] = [
			(nil, defaults), (7, defaults), ([String: Any](), defaults), (["enabled": "yes", "widgets": 3] as [String: Any], defaults),
			(["enabled": true, "widgets": ["weather", "note", "note", "timer"]] as [String: Any], BarConfig(enabled: true, widgets: [.note, .timer])),
			(["enabled": true, "widgets": [String]()] as [String: Any], BarConfig(enabled: true, widgets: [])),
		]
		for (json, bar) in cases {
			var expected = saved
			expected.bar = bar
			XCTAssertEqual(try load(bar: json), expected)
		}
	}

	func testWidgetsStayWithinTheLimitWithoutRepeats() {
		XCTAssertEqual(BarConfig(widgets: [.note, .timer, .note]).widgets, [.note, .timer])
		var bar = BarConfig(widgets: WidgetKind.allCases)
		XCTAssertEqual(bar.widgets, [.nowPlaying, .timer, .battery, .upNext, .activity])
		XCTAssertEqual(bar.usedTiles, BarConfig.maxTiles)
		XCTAssertFalse(bar.hasRoom(for: .note))

		bar.widgets.append(.note)
		XCTAssertEqual(bar.usedTiles, BarConfig.maxTiles)
		bar.widgets.removeFirst()
		XCTAssertTrue(bar.hasRoom(for: .nowPlaying))
		bar.widgets += [.note, .note]
		XCTAssertEqual(bar.widgets, [.timer, .battery, .upNext, .activity, .note])
		XCTAssertFalse(bar.hasRoom(for: .nowPlaying))
	}

	// MARK: Dock list

	func testReservingAndRemovingGivesTheListBack() {
		for others in samples {
			var list = others
			for count in [0, 4, 12, 1, 0] {
				list = DockLayout.reserve(count, in: list)
				let found = DockLayout.find(in: list)
				XCTAssertEqual(DockLayout.reservedCount(in: list), count)
				XCTAssertEqual(found.indexes, count == 0 ? [] : Array(0...count))
				XCTAssertTrue(found.isIntact)
				XCTAssertEqual(DockLayout.unmarkedSpacers(in: list), DockLayout.unmarkedSpacers(in: others))
				assertSame(Array(list.dropFirst(found.indexes.count)), others)
			}
			assertSame(list, others)
		}
	}

	func testSeparatorIsTheLastOfOurTiles() {
		XCTAssertEqual(DockLayout.reserve(3, in: [folder]).map { $0["tile-type"] as? String }, ["spacer-tile", "spacer-tile", "spacer-tile", "small-spacer-tile", "directory-tile"])
	}

	func testAnyOneMarkIsEnough() throws {
		for mark in ["GUID", "top", "data", "label"] {
			let list = try DockLayout.reserve(BarConfig.maxTiles, in: []).map { original in
				var tile = original
				var data = try XCTUnwrap(tile["tile-data"] as? DockLayout.Tile)
				if mark != "GUID" { tile["GUID"] = 7 }
				if mark != "top" { tile[DockLayout.markKey] = nil }
				if mark != "data" { data[DockLayout.markKey] = nil }
				if mark != "label" { data["file-label"] = "" }
				tile["tile-data"] = data
				return tile
			}
			// Through a property list, as the Dock gets it.
			let plist = try PropertyListSerialization.data(fromPropertyList: list, format: .binary, options: 0)
			let read = try XCTUnwrap(PropertyListSerialization.propertyList(from: plist, format: nil) as? [DockLayout.Tile])
			XCTAssertEqual(DockLayout.reservedCount(in: read), BarConfig.maxTiles, mark)
			XCTAssertTrue(DockLayout.reserve(0, in: read).isEmpty, mark)
		}
	}

	/// The build before widgets got wider left 6 tiles and the separator. Those are found and replaced, not added to.
	func testTilesOfTheOlderBuildAreReplaced() {
		let old = DockLayout.reserve(6, in: [folder])
		XCTAssertEqual(DockLayout.find(in: old).indexes.count, 7)
		XCTAssertTrue(DockLayout.find(in: old).isIntact)
		XCTAssertEqual(DockLayout.unmarkedSpacers(in: old), 0)
		assertSame(DockLayout.reserve(10, in: old), DockLayout.reserve(10, in: [folder]))
	}

	func testMovedOrMissingTilesAreNotIntact() {
		let list = DockLayout.reserve(2, in: [folder])
		func isIntact(_ order: [Int]) -> Bool { DockLayout.find(in: order.map { list[$0] }).isIntact }
		XCTAssertTrue(isIntact([3, 0, 1, 2]), "together at another place is fine")
		XCTAssertTrue(isIntact([0, 2, 3]), "one tile fewer still holds widgets")
		XCTAssertFalse(isIntact([0, 3, 1, 2]))
		XCTAssertFalse(isIntact([0, 1, 3]))
		XCTAssertFalse(isIntact([2, 0, 1, 3]))
	}

	private func spacer(_ type: String = "spacer-tile") -> DockLayout.Tile { ["GUID": Int.random(in: 1...1_000_000), "tile-type": type, "tile-data": DockLayout.Tile()] }

	/// What the Dock on some Macs makes of our tiles when it saves its list.
	private func stripped(_ count: Int) -> [DockLayout.Tile] { DockLayout.reserve(count, in: []).compactMap { $0["tile-type"] as? String }.map { spacer($0) } }

	func testTilesWithoutMarksAreFoundAgain() {
		let list = DockLayout.marked(stripped(4) + [folder], tiles: 5, ownSpacers: 0)
		XCTAssertEqual(DockLayout.find(in: list).indexes, Array(0...4))
		XCTAssertTrue(DockLayout.find(in: list).isIntact)
		assertSame(DockLayout.reserve(0, in: list), [folder])
		assertSame(DockLayout.reserve(6, in: list), DockLayout.reserve(6, in: [folder]))
	}

	func testOwnSpacersStayOwnWhenMarksAreLost() {
		let before = spacer(), after = spacer(), last = spacer()
		let list = DockLayout.marked([before] + stripped(4) + [after, folder, last], tiles: 5, ownSpacers: 3)
		XCTAssertEqual(DockLayout.find(in: list).indexes, Array(1...5))
		XCTAssertTrue(DockLayout.find(in: list).isIntact)
		assertSame(DockLayout.reserve(0, in: list), [before, after, folder, last])
	}

	func testRestIsFoundWhenOneWasDraggedOut() {
		let list = DockLayout.marked(stripped(4).dropFirst() + [folder], tiles: 5, ownSpacers: 0)
		XCTAssertEqual(DockLayout.find(in: list).indexes, Array(0...3))
		assertSame(DockLayout.reserve(0, in: list), [folder])
	}

	func testTwoSetsWithoutMarksBecomeOne() {
		let list = DockLayout.marked(stripped(4) + stripped(4) + [folder], tiles: 5, ownSpacers: 5, ownAtFirst: 0)
		XCTAssertEqual(DockLayout.find(in: list).indexes, Array(0...9))
		XCTAssertFalse(DockLayout.find(in: list).isIntact)
		assertSame(DockLayout.reserve(4, in: list), DockLayout.reserve(4, in: [folder]))
	}

	func testListStaysWhenNothingIsSurelyOurs() {
		let own = [spacer(), folder, spacer()]
		assertSame(DockLayout.marked(own, tiles: 5, ownSpacers: 2), own)

		let broken = Array(stripped(4).dropFirst()) + own
		assertSame(DockLayout.marked(broken, tiles: 5, ownSpacers: 2), broken)
		XCTAssertEqual(DockLayout.unmarkedSpacers(in: broken), 6)

		let full = DockLayout.reserve(4, in: own)
		assertSame(DockLayout.marked(full, tiles: 5, ownSpacers: 0), full)
		assertSame(DockLayout.marked(own, tiles: 0, ownSpacers: 0), own)
	}

	func testWholeSetWinsOverCounting() {
		let own = spacer()
		let list = DockLayout.marked([own] + stripped(4) + [folder], tiles: 5, ownSpacers: 0)
		XCTAssertEqual(DockLayout.find(in: list).indexes, Array(1...5))
		assertSame(DockLayout.reserve(0, in: list), [own, folder])
	}

	func testBlankTilesBesideMarkedOnesStayOwn() {
		let rest = Array(DockLayout.reserve(4, in: [folder]).dropFirst()) + [spacer()]
		assertSame(DockLayout.marked(rest, tiles: 5, ownSpacers: 0), rest)
	}

	func testOlderSetsOfAnotherSizeAreFoundInTheDoubledState() {
		let sets = stripped(4) + stripped(10) + stripped(1) + [folder]
		let list = DockLayout.marked(sets, tiles: 5, ownSpacers: 13, ownAtFirst: 0)
		XCTAssertEqual(DockLayout.find(in: list).indexes, Array(0...17))
		assertSame(DockLayout.reserve(0, in: list), [folder])

		// With a blank tile of the person's somewhere, the front of a longer row may be it.
		XCTAssertEqual(DockLayout.find(in: DockLayout.marked(sets, tiles: 5, ownSpacers: 13, ownAtFirst: 1)).indexes, Array(0...4) + Array(11...17))
		// Without the backup nothing says that the second set of five isn't the person's.
		assertSame(DockLayout.marked(sets, tiles: 5, ownSpacers: 13), sets)
	}

	func testOneSetLeftOfTheDoubledStateIsFound() {
		let list = DockLayout.marked(stripped(4) + [folder], tiles: 5, ownSpacers: 5, ownAtFirst: 0)
		XCTAssertEqual(DockLayout.find(in: list).indexes, Array(0...4))
		XCTAssertTrue(DockLayout.find(in: list).isIntact)
	}

	func testSingleSpacersStayOwnInTheDoubledState() {
		let front = spacer(), wide = spacer(), small = spacer("small-spacer-tile")
		let list = DockLayout.marked([front, front] + stripped(4) + [folder, wide, folder, small], tiles: 5, ownSpacers: 5, ownAtFirst: 0)
		XCTAssertEqual(DockLayout.find(in: list).indexes, Array(2...6))
		assertSame(DockLayout.reserve(0, in: list), [front, front, folder, wide, folder, small])
	}

	func testASetOfThePersonsOwnIsNeverTaken() {
		// The person had five blank tiles before Bar, in the form of one of our sets.
		let two = stripped(4) + [folder] + stripped(4)
		assertSame(DockLayout.marked(two, tiles: 5, ownSpacers: 5, ownAtFirst: 5), two)
		assertSame(DockLayout.marked(two, tiles: 5, ownSpacers: 5), two)
		XCTAssertEqual(DockLayout.find(in: DockLayout.marked(two, tiles: 5, ownSpacers: 5, ownAtFirst: 0)).indexes, Array(0...4) + Array(6...10))
		// More sets than the blank tiles the person didn't have.
		assertSame(DockLayout.marked(two, tiles: 5, ownSpacers: 8, ownAtFirst: 3), two)
	}

	func testBlankTilesThatAreNoSetStayOwn() {
		// Ours were taken out and a wide one added.
		let one = [spacer(), folder]
		assertSame(DockLayout.marked(one, tiles: 5, ownSpacers: 0, ownAtFirst: 0), one)
		let noSeparator = Array(stripped(4).dropLast()) + [folder]
		assertSame(DockLayout.marked(noSeparator, tiles: 5, ownSpacers: 0, ownAtFirst: 0), noSeparator)
		let apart = stripped(2) + [folder, spacer()]
		assertSame(DockLayout.marked(apart, tiles: 5, ownSpacers: 0, ownAtFirst: 0), apart)
		// The smallest set there is, one widget of one tile.
		XCTAssertEqual(DockLayout.find(in: DockLayout.marked(stripped(1) + [folder], tiles: 2, ownSpacers: 0)).indexes, [0, 1])
	}

	func testDockThatDropsMarksIsRemembered() {
		let raw = stripped(4) + [folder]
		XCTAssertTrue(DockLayout.strips(raw: raw, list: DockLayout.marked(raw, tiles: 5, ownSpacers: 0)))
		XCTAssertFalse(DockLayout.strips(raw: raw, list: raw))
		// Right after our own restart, when the tiles we added can't be told.
		XCTAssertTrue(DockLayout.strips(raw: raw, list: raw, afterEdit: .lostMarks))
		XCTAssertFalse(DockLayout.strips(raw: raw, list: raw, afterEdit: .changed))
		let kept = DockLayout.reserve(2, in: [spacer(), folder])
		XCTAssertFalse(DockLayout.strips(raw: kept, list: kept, afterEdit: .lostMarks))
		XCTAssertFalse(DockLayout.strips(raw: kept, list: kept))
	}

	func testNoSecondSetWhenThePersonTookTheirBlankTilesOut() {
		// Ours are the two, and the two the person had are gone. By the numbers alone nothing is missing.
		let list = DockLayout.marked(stripped(1) + [folder], tiles: 2, ownSpacers: 2, ownAtFirst: 2)
		XCTAssertTrue(DockLayout.find(in: list).indexes.isEmpty)
		XCTAssertTrue(DockLayout.hasLostMarks(in: list, tiles: 2, ownSpacers: 2, strips: true))
		XCTAssertFalse(DockLayout.hasLostMarks(in: list, tiles: 2, ownSpacers: 2, strips: false))
	}

	func testLostMarksOnlyWhenBlankTilesAreUnexplained() {
		let whole = DockLayout.marked(stripped(4) + [folder], tiles: 5, ownSpacers: 0)
		XCTAssertFalse(DockLayout.hasLostMarks(in: whole, tiles: 5, ownSpacers: 0, strips: true))
		// One dragged out: all that are left are recognised, so the set may be repaired.
		let short = DockLayout.marked(stripped(3) + [folder], tiles: 5, ownSpacers: 0)
		XCTAssertFalse(DockLayout.hasLostMarks(in: short, tiles: 5, ownSpacers: 0, strips: true))
		XCTAssertFalse(DockLayout.hasLostMarks(in: [folder], tiles: 5, ownSpacers: 0, strips: true))
		// A Dock that keeps marks: the person's own tile beside nothing of ours is just theirs.
		XCTAssertFalse(DockLayout.hasLostMarks(in: [spacer(), folder], tiles: 5, ownSpacers: 1, strips: false))
		XCTAssertTrue(DockLayout.hasLostMarks(in: [spacer(), spacer(), folder], tiles: 5, ownSpacers: 1, strips: false))
		XCTAssertTrue(DockLayout.hasLostMarks(in: [spacer(), folder], tiles: 5, ownSpacers: 1, strips: true))
	}

	func testEditThatLostItsMarksIsDone() {
		let own = spacer()
		let list = DockLayout.marked(stripped(4) + [own, folder], tiles: 5, ownSpacers: 1)
		XCTAssertEqual(DockLayout.outcome(of: list, wanted: 4, ownSpacers: 1), .done)
		XCTAssertEqual(DockLayout.outcome(of: DockLayout.reserve(4, in: [own, folder]), wanted: 4, ownSpacers: 1), .done)
		XCTAssertEqual(DockLayout.outcome(of: [own, folder], wanted: 0, ownSpacers: 1), .done)
	}

	func testNoSecondSetAfterUnknownBlankTilesAppeared() {
		let own = spacer()
		// Marks gone and the separator became a wide tile, so nothing tells them from the person's.
		let unknown = (0..<5).map { _ in spacer() } + [own, folder]
		XCTAssertEqual(DockLayout.outcome(of: DockLayout.marked(unknown, tiles: 5, ownSpacers: 1), wanted: 4, ownSpacers: 1), .lostMarks)
	}

	func testSavedListWithNewBlankTilesEndsTheEdit() {
		// Read back right after the write: not the list that was written, and it holds blank tiles nobody had before.
		XCTAssertEqual(DockLayout.outcome(of: stripped(4) + [folder], wanted: 4, ownSpacers: 0), .lostMarks)
		XCTAssertEqual(DockLayout.outcome(of: [spacer(), spacer(), folder], wanted: 4, ownSpacers: 1), .lostMarks)
		// Another program changed something else: the old record still holds, and one more try is safe.
		XCTAssertEqual(DockLayout.outcome(of: [spacer(), folder], wanted: 4, ownSpacers: 1), .changed)
		XCTAssertEqual(DockLayout.outcome(of: [folder], wanted: 4, ownSpacers: 0), .changed)
	}

	func testBlankTilesThatCameBackAreStillUnknown() {
		let old = stripped(4) + stripped(4) + [folder]
		XCTAssertTrue(DockLayout.isCleared(DockLayout.withoutSpacers(old)))
		// The Dock saved its old list over the cleared one. With the record put back, the banner shows as before.
		XCTAssertFalse(DockLayout.isCleared(old))
		let list = DockLayout.marked(old, tiles: 5, ownSpacers: 5)
		XCTAssertTrue(DockLayout.hasLostMarks(in: list, tiles: 5, ownSpacers: 5, strips: false))
		XCTAssertFalse(DockLayout.hasLostMarks(in: list, tiles: 0, ownSpacers: 0, strips: true))
	}

	func testEditThatTheDockOverwroteMayBeTriedAgain() {
		let own = spacer()
		XCTAssertEqual(DockLayout.outcome(of: [own, folder], wanted: 4, ownSpacers: 1), .changed)
		XCTAssertEqual(DockLayout.outcome(of: DockLayout.reserve(3, in: [own, folder]), wanted: 4, ownSpacers: 1), .changed)
	}

	// MARK: Items on screen

	private let app = DockItem(subrole: "AXApplicationDockItem", title: "Finder"), divider = DockItem(subrole: "AXSeparatorDockItem", title: "")
	private let blank = DockItem(subrole: "AXSpacerDockItem", title: ""), downloads = DockItem(subrole: "AXFolderDockItem", title: "Downloads")
	private let window = DockItem(subrole: "AXMinimizedWindowDockItem", title: "Window"), trash = DockItem(subrole: "AXTrashDockItem", title: "Trash")

	func testPickingTiles() {
		let items = [app, blank, divider, app, divider, blank, blank, blank, downloads, blank, window, trash]
		XCTAssertEqual(DockItems.pick([0, 1, 2], othersCount: 5, from: items), [5, 6, 7])
		XCTAssertEqual(DockItems.pick([0], othersCount: 1, from: [app, divider, downloads, trash]), [], "never an item with content")
		XCTAssertEqual(DockItems.pick([0, 1], othersCount: 9, from: [app, trash]), [])
		XCTAssertEqual(DockItems.pick([3], othersCount: 2, from: items), [])
	}

	private let display = CGRect(x: 0, y: 0, width: 1728, height: 1117)
	private func geometry(_ frames: [CGRect] = [], separator: CGRect = .zero, iconSize: CGFloat = 58, magnifiedSize: CGFloat? = 65) -> DockGeometry {
		DockGeometry(tileFrames: frames, separator: separator, display: display, restWidth: iconSize + 4, magnifiedSize: magnifiedSize)
	}

	/// Five tiles and the separator, as wide as recorded on the user's Mac: 326 at rest, up to 353 with the pointer on them.
	private func slots(width: Double) -> [CGRect] {
		let scale = width / 326, sizes = [62, 62, 62, 62, 62, 16].map { $0 * scale }
		return sizes.indices.map { CGRect(x: 1600 - width + sizes[..<$0].reduce(0, +), y: 1029, width: sizes[$0], height: 78) }
	}

	func testFramesForWidgets() {
		let frames = (0..<4).map { CGRect(x: 100 + 66 * Double($0), y: 21.5, width: 66, height: 82) }
		XCTAssertEqual(geometry(frames).frames(for: [.note, .activity, .sound, .timer]), [frames[0], CGRect(x: 166, y: 21.5, width: 132, height: 82), frames[3], .null])
	}

	/// Measured with icons of 58 that magnify to 65: the glass runs from 5 to 83 above the bottom of the display, the Dock's divider is 58 high.
	func testMeasuredPlaces() {
		for scale in [1.0, 2] {
			let geometry = geometry(separator: slots(width: 326)[5])
			XCTAssertEqual(geometry.glass(scale: scale), CGRect(x: 0, y: 1117 - 83, width: 1728, height: 78))
			XCTAssertEqual(geometry.separatorLine(scale: scale), CGRect(x: 1592, y: 1117 - 73, width: 1 / scale, height: 58))
			XCTAssertEqual(geometry.moved(by: 40).separatorLine(scale: scale), geometry.separatorLine(scale: scale))
			XCTAssertEqual(geometry.place(in: CGRect(x: 100, y: 0, width: 248, height: 78), tiles: 4, scale: scale, isStill: true)?.frame, CGRect(x: 103, y: 1117 - 71, width: 242, height: 54))
			XCTAssertNil(geometry.place(in: .null, tiles: 1, scale: scale, isStill: true))
		}
		XCTAssertEqual(geometry(iconSize: 62).glass(scale: 1).height, 78, "also measured")
	}

	func testGlassFollowsTheSettings() {
		XCTAssertEqual(geometry(magnifiedSize: nil).glass(scale: 1).height, 71, "no magnification")
		XCTAssertEqual(geometry(magnifiedSize: 40).glass(scale: 1).height, 71, "magnified would be smaller")
		XCTAssertEqual(geometry(iconSize: 47.3, magnifiedSize: 40).glass(scale: 2).height, 60.5, "too long for the display")
	}

	func testWidgetsGrowWithTheirSlots() throws {
		for (scale, tiles) in [(1.0, 1), (2, 1), (1, 4), (2, 4)] {
			let geometry = geometry(), rest = 62 * Double(tiles), glass = geometry.glass(scale: scale)
			var last = 1.0
			for step in 0...700 {
				let width = rest * (1 + Double(step) / 5000)
				let slot = CGRect(x: 100.3 - Double(step) / 90, y: 0, width: width, height: 78)
				let place = try XCTUnwrap(geometry.place(in: slot, tiles: tiles, scale: scale, isStill: false))
				XCTAssertEqual(place.size, CGSize(width: rest - 6, height: 54), "laid out once")
				XCTAssertEqual(place.center.x, slot.midX, accuracy: 0.0001)
				XCTAssertEqual(place.center.y, glass.midY)
				XCTAssertGreaterThanOrEqual(place.growth, last)
				XCTAssertLessThan(place.growth - last, 0.003)
				XCTAssertEqual(place.growth, width / rest, accuracy: 0.002)
				last = place.growth
			}
			let small = try XCTUnwrap(geometry.place(in: CGRect(x: 0, y: 0, width: rest - 20, height: 78), tiles: tiles, scale: scale, isStill: true))
			XCTAssertEqual(small.growth, 1)
			let large = try XCTUnwrap(geometry.place(in: CGRect(x: 0, y: 0, width: rest * 2, height: 78), tiles: tiles, scale: scale, isStill: true))
			XCTAssertEqual(large.frame.height, 68, accuracy: 0.001, "stays inside the glass")
		}
	}

	func testGapsStayEven() throws {
		for width in 326...353 {
			let slots = slots(width: Double(width)), geometry = geometry(slots.dropLast(), separator: slots[5])
			let frames = zip([WidgetKind.nowPlaying, .sound], geometry.frames(for: [.nowPlaying, .sound])).map { geometry.place(in: $1, tiles: $0.tiles, scale: 1, isStill: false)!.frame }
			let gap = 3 * Double(width) / 326
			XCTAssertEqual(frames[0].minX - slots[0].minX, gap, accuracy: 0.02)
			XCTAssertEqual(frames[1].minX - frames[0].maxX, 2 * gap, accuracy: 0.02)
			XCTAssertEqual(slots[5].minX - frames[1].maxX, gap, accuracy: 0.02)
			XCTAssertEqual(frames[0].height, frames[1].height, accuracy: 0.02)
		}
	}

	func testWholePixelsOnlyWhileStill() {
		let slot = CGRect(x: 100.3, y: 0, width: 62, height: 78), geometry = geometry()
		XCTAssertEqual(geometry.place(in: slot, tiles: 1, scale: 1, isStill: true)?.frame.minX, 103)
		XCTAssertEqual(geometry.place(in: slot, tiles: 1, scale: 2, isStill: true)?.frame.minX, 103.5)
		XCTAssertEqual(geometry.place(in: slot, tiles: 1, scale: 1, isStill: false)?.frame.minX ?? 0, 103.3, accuracy: 0.0001)
	}

	func testRestWidth() {
		func tiles(_ widths: Double...) -> [CGRect] { widths.map { CGRect(x: 0, y: 0, width: $0, height: $0 + 16) } }
		func basis(_ iconSize: Double?, items: Int = 20) -> DockRestSize.Basis { .init(iconSize: iconSize, itemCount: items, display: display) }

		var rest = DockRestSize()
		XCTAssertEqual(rest.update(tiles(69, 68), isStill: false, basis: basis(58)), 62, "opened with the pointer on our tiles")
		XCTAssertEqual(rest.update(tiles(62, 69), isStill: true, basis: basis(58)), 62)
		XCTAssertEqual(rest.update(tiles(5, 62), isStill: false, basis: basis(58)), 62, "a new tile starts out tiny")
		XCTAssertEqual(rest.update(tiles(84, 90), isStill: false, basis: basis(80)), 84, "larger")
		XCTAssertEqual(rest.update(tiles(44, 50), isStill: true, basis: basis(40)), 44, "smaller")

		XCTAssertEqual(rest.update(tiles(51, 58), isStill: true, basis: basis(58)), 51, "too long for the display")
		XCTAssertEqual(rest.update(tiles(57, 58), isStill: true, basis: basis(58)), 51, "magnified")
		XCTAssertEqual(rest.update(tiles(55, 55), isStill: true, basis: basis(58, items: 18)), 55, "fewer items leave more space")
		XCTAssertEqual(rest.update(tiles(66, 70), isStill: true, basis: basis(nil)), 66, "no setting saved")
	}

	// MARK: Sliding

	/// Bottom edges the Dock reported on the user's Mac, with the time of each read in ms. The display ends at 1117 and the tiles are 82 high.
	private let slidesOut: [[(Double, CGFloat)]] = [
		[(4421, 1107), (4437, 1110.8), (4454, 1137.3), (4469, 1173.8), (4477, 1188.3), (4491, 1196.5)],
		[(281, 1107), (295, 1110.5), (309, 1120.3), (322, 1154.1), (337, 1172.2), (348, 1186.6)],
		[(703, 1107), (717, 1110.8), (736, 1136.6), (761, 1186.5), (774, 1196.2)],
		[(14497, 1107), (14511, 1110.8), (14527, 1121.5), (14541, 1155.8), (14550, 1173.7), (14563, 1188.2)],
	]
	private let slideIn: [(Double, CGFloat)] = [(14, 1151.3), (39, 1109.2), (58, 1107), (72, 1107)]

	private func phases(_ reads: [(Double, CGFloat)], _ reveal: inout DockReveal) -> [DockReveal.Phase] {
		reads.map {
			reveal.update(bottom: $0.1, displayBottom: 1117, time: $0.0 / 1000)
			return reveal.phase
		}
	}

	private func openDock() -> DockReveal {
		var reveal = DockReveal()
		_ = phases([(0, 1107), (10, 1107)], &reveal)
		return reveal
	}

	func testWidgetsLeaveWithTheFirstMovingFrame() {
		for slide in slidesOut {
			var reveal = openDock()
			XCTAssertEqual(phases(slide, &reveal), [.shown] + slide.dropFirst().map { _ in .waiting })
			reveal.hide()
			XCTAssertEqual(reveal.phase, .hidden)
			XCTAssertEqual(reveal.rest(onDisplayEndingAt: 1117), 1107)
			XCTAssertEqual(reveal.rest(onDisplayEndingAt: 900), 890, "another display")
		}
	}

	func testWidgetsComeWhenTheDockArrives() {
		var reveal = openDock()
		reveal.hide()
		XCTAssertEqual(phases(slideIn, &reveal), [.waiting, .shown, .shown, .shown])
		for slide in slidesOut {
			reveal.hide()
			let reversed = slide.reversed().enumerated().map { (Double($0 * 14), $1.1) }
			for (read, phase) in zip(reversed, phases(reversed, &reveal)) { XCTAssertEqual(phase, abs(read.1 - 1107) <= 4 ? .shown : .waiting) }
		}

		var unknown = DockReveal()
		XCTAssertEqual(phases(slideIn, &unknown), [.waiting, .waiting, .waiting, .shown], "two equal reads when the place isn't known yet")
	}

	func testReversalsAndPauses() {
		var reveal = openDock()
		XCTAssertEqual(phases([(100, 1110.8), (114, 1137), (128, 1121), (142, 1109.5), (156, 1107)], &reveal), [.waiting, .waiting, .waiting, .shown, .shown], "turned half way")
		XCTAssertEqual(phases([(200, 1137), (208, 1137), (216, 1150)], &reveal), [.waiting, .waiting, .waiting], "two reads in one frame")
		XCTAssertEqual(phases([(300, 1199), (400, 1199), (500, 1199)], &reveal), [.waiting, .waiting, .waiting], "standing still off the display")
		XCTAssertEqual(phases([(600, 1100), (640, 1100), (660, 1100)], &reveal), [.waiting, .waiting, .shown], "a new place")
		XCTAssertEqual(reveal.rest(onDisplayEndingAt: 1117), 1100)
	}

	func testTilesTheDockDoesntShow() {
		var missing = MissingTiles()
		func isMissing(_ time: Double, items: Int = 12, areFound: Bool = false) -> Bool {
			missing.update(itemCount: items, areFound: areFound, time: time)
			return missing.areMissing
		}
		XCTAssertFalse(isMissing(100))
		XCTAssertFalse(isMissing(104.9))
		XCTAssertTrue(isMissing(105))
		XCTAssertTrue(isMissing(106, items: 0), "a failed read doesn't clear it")
		missing.interrupt()
		XCTAssertTrue(missing.areMissing, "nor does a Dock that hides")
		XCTAssertTrue(isMissing(200))
		XCTAssertFalse(isMissing(200.5, areFound: true), "goes away by itself")

		XCTAssertFalse(isMissing(201), "counts from the start again")
		XCTAssertFalse(isMissing(204, items: 0), "the Dock's items couldn't be read")
		XCTAssertFalse(isMissing(207))
		missing.interrupt()
		XCTAssertFalse(isMissing(213), "the Dock was hidden in between")
		XCTAssertFalse(isMissing(217.9))
		XCTAssertTrue(isMissing(218))
	}

	// MARK: Leaving a card

	func testAreaOfACard() {
		let card = CGRect(x: 100, y: 110, width: 290, height: 200), widget = CGRect(x: 210, y: 0, width: 66, height: 98)
		func isInside(_ x: Double, _ y: Double) -> Bool { CardRule.contains(CGPoint(x: x, y: y), card: card, widget: widget) }
		for (x, y) in [(100, 110), (390, 310), (240, 50), (240, 0), (120, 104), (380, 109)] as [(Double, Double)] { XCTAssertTrue(isInside(x, y), "\(x) \(y)") }
		for (x, y) in [(300, 50), (150, 98), (99, 150), (240, 311), (95, 104)] as [(Double, Double)] { XCTAssertFalse(isInside(x, y), "\(x) \(y)") }
	}

	func testCardClosesWhenThePointerLeaves() {
		var rule = CardRule()
		func shouldClose(_ isInside: Bool, _ time: Double, isBusy: Bool = false, isDockHiding: Bool = false) -> Bool {
			rule.shouldClose(isInside: isInside, isBusy: isBusy, isDockHiding: isDockHiding, time: time)
		}
		XCTAssertFalse(shouldClose(false, 1), "opened from a menu")
		XCTAssertFalse(shouldClose(false, 9, isDockHiding: true))
		XCTAssertFalse(shouldClose(true, 10))
		XCTAssertFalse(shouldClose(true, 11, isDockHiding: true), "the Dock hides because the pointer is in the card")
		XCTAssertFalse(shouldClose(false, 12))
		XCTAssertFalse(shouldClose(false, 12.1))
		XCTAssertFalse(shouldClose(true, 12.11), "cut a corner")
		XCTAssertFalse(shouldClose(false, 12.2))
		XCTAssertTrue(shouldClose(false, 12.33))

		XCTAssertFalse(shouldClose(true, 20))
		XCTAssertFalse(shouldClose(false, 21, isBusy: true), "dragging")
		XCTAssertFalse(shouldClose(false, 25, isBusy: true, isDockHiding: true))
		XCTAssertFalse(shouldClose(false, 25.1), "just let go")
		XCTAssertTrue(shouldClose(false, 25.23))
		XCTAssertTrue(shouldClose(false, 25.11, isDockHiding: true))
	}

	// MARK: Card and note

	func testCardStaysOnTheDisplay() {
		let (size, area) = (CGSize(width: 260, height: 200), CGRect(x: -500, y: 0, width: 1000, height: 700))
		func origin(_ x: Double, _ y: Double = 10) -> CGPoint { CardPlacement.origin(for: size, above: CGRect(x: x, y: y, width: 66, height: 82), in: area) }
		XCTAssertEqual(origin(0), CGPoint(x: -97, y: 104))
		XCTAssertEqual(origin(-500), CGPoint(x: -492, y: 104))
		XCTAssertEqual(origin(434), CGPoint(x: 232, y: 104))
		XCTAssertEqual(origin(0, 600).y, 492)
	}

	func testNote() throws {
		let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
		defer { try? FileManager.default.removeItem(at: folder) }
		let store = NoteStore(folder: folder)
		XCTAssertEqual(try store.load(), "")
		XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
		for text in ["Milk\nčaj 👋\n", ""] {
			try store.save(text)
			XCTAssertEqual(try store.load(), text)
		}

		try Data([0xFF, 0xFE, 0xFF]).write(to: folder.appending(path: "note.txt"))
		XCTAssertThrowsError(try store.load(), "an unreadable note is not an empty one")
	}
}
