import XCTest
@testable import MacTweaksCore

final class StoreTests: XCTestCase {
	private var folder: URL!
	private var url: URL { folder.appending(path: "MacTweaks/config.json") }
	private var oldURL: URL { folder.appending(path: "HoldPad/config.json") }

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
	}

	override func tearDownWithError() throws {
		try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.deletingLastPathComponent().path)
		try? FileManager.default.removeItem(at: folder)
	}

	private func writeRaw(_ text: String, to target: URL? = nil) throws {
		let url = target ?? url
		try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
		try Data(text.utf8).write(to: url)
	}

	private func files() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path) }

	func testMissingFileIsNotCorruption() {
		let (config, issue) = ConfigStore(url: url).loadReportingIssue()
		XCTAssertEqual(config.layouts.map(\.name), ["Everything"])
		XCTAssertNil(issue)
		XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
	}

	func testSaveThenLoad() throws {
		let store = ConfigStore(url: url)
		var config = Config(haptics: false)
		try store.save(config)
		config.enabled = false
		try store.save(config)
		XCTAssertEqual(store.load(), config)
		XCTAssertEqual(try files(), ["config.json"])
	}

	func testMissingOrUnknownStyleKeepsEverythingElse() throws {
		let app = Layout(name: "Safari", bundleID: "com.apple.Safari", buttons: [PadButton(title: "A", action: .copy)], bottom: .scroll)
		let saved = Config(enabled: false, indicatorMode: .wholePad, haptics: false, style: .flat, layouts: [.everything, app])
		var expected = saved
		expected.style = .transparent
		let store = ConfigStore(url: url)
		for style in [nil, "liquidGlass", "neon", 7] as [Any?] {
			var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as? [String: Any])
			json["style"] = style
			try writeRaw(String(decoding: JSONSerialization.data(withJSONObject: json), as: UTF8.self))
			let (config, issue) = store.loadReportingIssue()
			XCTAssertEqual(config, expected)
			XCTAssertNil(issue)
			try store.save(config)
			XCTAssertEqual(store.load(), expected)
			XCTAssertEqual(try files(), ["config.json"])
		}
	}

	func testMissingOrInvalidFeedbackSettingsKeepEverythingElse() throws {
		let saved = Config(enabled: false, haptics: false, hapticStrength: 1, hapticSpacing: -1, volumeSound: true, style: .flat)
		let store = ConfigStore(url: url)
		for (value, number) in [(nil, 0), ("high", 0), (0.5, 0), (99, 2), (-99, -2)] as [(Any?, Int)] {
			var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as? [String: Any])
			for key in ["hapticStrength", "hapticSpacing", "volumeSound"] { json[key] = value }
			try writeRaw(String(decoding: JSONSerialization.data(withJSONObject: json), as: UTF8.self))
			var expected = saved
			(expected.hapticStrength, expected.hapticSpacing, expected.volumeSound) = (number, number, false)
			let (config, issue) = store.loadReportingIssue()
			XCTAssertEqual(config, expected)
			XCTAssertNil(issue)
		}
	}

	func testUnreadableFilesAreMovedAside() throws {
		for text in ["{ not json", "{}", #"{"version": 99}"#] {
			try writeRaw(text)
			let (config, issue) = ConfigStore(url: url).loadReportingIssue()
			XCTAssertTrue(config.enabled)
			guard case .movedAside(let backup) = issue else { return XCTFail("no backup for \(text)") }

			XCTAssertTrue(backup.lastPathComponent.hasPrefix("config.corrupt-"))
			XCTAssertEqual(try String(contentsOf: backup, encoding: .utf8), text)
			XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
			try FileManager.default.removeItem(at: backup)
		}
	}

	func testFailedMoveNeverOverwritesTheOriginal() throws {
		try writeRaw("precious")
		let parent = url.deletingLastPathComponent().path
		try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: parent)
		let store = ConfigStore(url: url)
		XCTAssertEqual(store.loadReportingIssue().issue, .couldNotMoveAside)
		XCTAssertThrowsError(try store.save(Config()))
		XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "precious")

		// Once the folder is writable again, saving keeps the original as a backup.
		try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: parent)
		try store.save(Config())
		let backup = try XCTUnwrap(files().first { $0.hasPrefix("config.corrupt-") })
		XCTAssertEqual(try String(contentsOfFile: parent + "/" + backup, encoding: .utf8), "precious")
	}

	func testOldSettingsAreCopiedOnce() throws {
		let old = Config(enabled: false, haptics: false, style: .flat)
		try ConfigStore(url: oldURL).save(old)
		let bytes = try Data(contentsOf: oldURL)
		let store = ConfigStore(url: url, oldURL: oldURL)
		let (config, issue) = store.loadReportingIssue()
		XCTAssertEqual(config, old)
		XCTAssertNil(issue)
		XCTAssertEqual(try Data(contentsOf: url), bytes)

		try store.save(Config())
		XCTAssertTrue(store.load().enabled)
		XCTAssertEqual(try Data(contentsOf: oldURL), bytes)
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: oldURL.deletingLastPathComponent().path), ["config.json"])
	}

	func testExistingSettingsWinOverOldOnes() throws {
		try ConfigStore(url: oldURL).save(Config(enabled: false))
		try ConfigStore(url: url).save(Config(haptics: false))
		let config = ConfigStore(url: url, oldURL: oldURL).load()
		XCTAssertTrue(config.enabled)
		XCTAssertFalse(config.haptics)
	}

	func testNoOldSettingsGiveDefaultsWithoutFiles() {
		let (config, issue) = ConfigStore(url: url, oldURL: oldURL).loadReportingIssue()
		XCTAssertTrue(config.enabled)
		XCTAssertNil(issue)
		XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
	}

	func testUnreadableOldSettingsAreMovedAsideInTheNewFolderOnce() throws {
		try writeRaw("{ not json", to: oldURL)
		let store = ConfigStore(url: url, oldURL: oldURL)
		guard case .movedAside(let backup) = store.loadReportingIssue().issue else { return XCTFail("no backup") }

		XCTAssertEqual(backup.deletingLastPathComponent().path, url.deletingLastPathComponent().path)
		XCTAssertEqual(try String(contentsOf: oldURL, encoding: .utf8), "{ not json")
		XCTAssertNil(store.loadReportingIssue().issue)
		XCTAssertEqual(try files(), [backup.lastPathComponent])
	}

	func testFailedCopyKeepsTheOldSettingsAndTriesAgain() throws {
		try ConfigStore(url: oldURL).save(Config(enabled: false))
		let parent = url.deletingLastPathComponent()
		try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
		try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: parent.path)
		let store = ConfigStore(url: url, oldURL: oldURL)
		let (config, issue) = store.loadReportingIssue()
		XCTAssertTrue(config.enabled)
		XCTAssertEqual(issue, .couldNotCopyOldSettings)
		XCTAssertFalse(ConfigStore(url: oldURL).load().enabled)

		try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: parent.path)
		XCTAssertFalse(store.load().enabled)
	}

	func testLayoutFileRoundTripGetsFreshIDs() throws {
		let original = Layout.everything
		let file = try LayoutFile.encode(original)
		XCTAssertTrue(String(decoding: file, as: UTF8.self).contains(#""format" : "holdpad-layout""#))
		var decoded = try LayoutFile.decode(file)
		XCTAssertNotEqual(decoded.id, original.id)
		XCTAssertTrue(Set(decoded.buttons.map(\.id)).isDisjoint(with: original.buttons.map(\.id)))
		XCTAssertTrue(Set(decoded.shapes.map(\.id)).isDisjoint(with: original.shapes.map(\.id)))

		decoded.id = original.id
		for index in original.buttons.indices { decoded.buttons[index].id = original.buttons[index].id }
		for index in original.shapes.indices { decoded.shapes[index].id = original.shapes[index].id }
		XCTAssertEqual(decoded, original)
	}

	func testLayoutFileKeepsOnlySoManyShapesSamplesAndPoints() throws {
		let stroke = (0..<1500).map { CGPoint(x: Double($0), y: 0) }
		let shapes = (0..<52).map { Shape(name: "\($0)", samples: Array(repeating: $0 == 0 ? stroke : [], count: 12)) }
		let decoded = try LayoutFile.decode(LayoutFile.encode(Layout(name: "Big", shapes: shapes)))
		XCTAssertEqual(decoded.shapes.count, 50)
		XCTAssertEqual(decoded.shapes[0].samples.count, 10)
		XCTAssertEqual(decoded.shapes[0].samples[0].count, 1000)
		XCTAssertEqual(decoded.shapes[0].samples[0].first, stroke.first)
		XCTAssertEqual(decoded.shapes[0].samples[0].last, stroke.last)
	}

	func testFarReachingActionsOfALayoutAreNamed() {
		XCTAssertEqual(LayoutFile.farReaching(in: .everything), [])

		let layout = Layout(
			buttons: [PadButton(title: "Play", action: .openFile(path: "/tmp/run.command")), PadButton(title: "Copy", action: .copy), PadButton(title: "Mail", action: .openApp(bundleID: "com.apple.mail"))],
			left: .custom(up: .typeText("rm -rf\n~"), down: .volumeDown), right: .volume, bottom: .custom(up: .openLink(url: "ssh://example.com"), down: .runShortcut(name: "Send")),
			shapes: [Shape(name: "Circle", action: .openFolder(path: "~/Documents")), Shape(name: "Line", action: .shortcut(KeyCombo(keyCode: 0)))]
		)
		XCTAssertEqual(LayoutFile.farReaching(in: layout), [
			"Button Play: opens the file /tmp/run.command", "Left edge: types “rm -rf ~”", "Bottom edge: opens ssh://example.com",
			"Bottom edge: runs the Shortcut “Send”", "Shape Circle: opens the folder ~/Documents",
		])
		let long = LayoutFile.farReaching(in: Layout(buttons: [PadButton(title: "A", action: .typeText(String(repeating: "x", count: 500)))]))
		XCTAssertEqual(long.first?.count, "Button A: types “”".count + 81)
	}

	func testLayoutFileErrors() {
		let cases: [(String, LayoutFileError)] = [
			("nope", .notJSON), ("", .notJSON), ("[1]", .wrongFormat), (#"{"format":"other","version":1}"#, .wrongFormat),
			(#"{"format":"holdpad-layout","version":2,"layout":{}}"#, .newerVersion(2)),
			(#"{"format":"holdpad-layout"}"#, .damaged), (#"{"format":"holdpad-layout","version":1,"layout":{}}"#, .damaged),
		]
		for (text, expected) in cases {
			XCTAssertThrowsError(try LayoutFile.decode(Data(text.utf8)), text) { error in
				XCTAssertEqual(error as? LayoutFileError, expected, text)
				XCTAssertFalse(error.localizedDescription.isEmpty)
			}
		}
	}
}
