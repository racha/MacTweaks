import XCTest
@testable import MacTweaksCore

final class ModelTests: XCTestCase {
	private let actions: [PadAction] = [
		.none, .playPause, .nextTrack, .previousTrack, .volumeUp, .volumeDown, .mute,
		.brightnessUp, .brightnessDown, .sleepDisplay, .lockScreen,
		.screenshotScreen, .screenshotSelection, .screenshotToolbar,
		.missionControl, .appWindows, .showDesktop, .spotlight,
		.copy, .paste, .cut, .undo, .redo, .selectAll,
		.newTab, .closeTab, .nextTab, .previousTab, .back, .forward, .reload, .minimize, .fullScreen, .lastApp,
		.openApp(bundleID: "com.apple.Safari"), .openFile(path: "/tmp/a b"), .openFolder(path: "/tmp"), .openLink(url: "https://example.com"),
		.shortcut(KeyCombo(keyCode: 48, modifiers: [.control, .shift])), .typeText("héllo 👋"), .runShortcut(name: "Focus"),
	]
	private let sliders: [SliderAction] = [
		.volume, .brightness, .keyboardBrightness, .scroll, .zoom, .switchApps, .switchTabs, .switchDesktops, .undoRedo, .trackPosition,
		.custom(up: .volumeUp, down: .typeText("x")),
	]

	private func roundTrip<T: Codable>(_ value: T) throws -> T { try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value)) }

	private func decodeLayout(_ change: (inout [String: Any]) -> Void) throws -> Layout {
		var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(Layout.everything)) as? [String: Any])
		change(&json)
		return try JSONDecoder().decode(Layout.self, from: JSONSerialization.data(withJSONObject: json))
	}

	func testEveryActionRoundTrips() throws {
		XCTAssertEqual(try roundTrip(actions), actions)
		XCTAssertEqual(try roundTrip(sliders), sliders)
	}

	func testConfigRoundTrips() throws {
		let layout = Layout(name: "Safari", bundleID: "com.apple.Safari", buttons: [PadButton(title: "A", action: .copy, weight: 2)], bottom: .scroll, drawEnabled: false)
		let keys = [ModifierKey(kind: .fn), ModifierKey(kind: .shift, side: .left)]
		let config = Config(
			enabled: false, activationKey: ActivationKey(keys: keys), indicatorMode: .wholePad,
			indicatorPlacement: .besidePointer, haptics: false, hapticStrength: -1, hapticSpacing: 2, volumeSound: true,
			style: .flat, layouts: [.everything, layout]
		)
		XCTAssertEqual(try roundTrip(config), config)
		XCTAssertEqual(try roundTrip(Config()).layouts[0].shapes[0].samples.count, 4)
	}

	func testKeyOnlyHoldsThePadWithATrackpad() {
		let (rightCommand, leftCommand): (UInt64, UInt64) = (0x100010, 0x100008)
		XCTAssertTrue(Config().holdsPad(rawFlags: rightCommand, hasTrackpad: true))
		XCTAssertFalse(Config().holdsPad(rawFlags: rightCommand, hasTrackpad: false))
		XCTAssertFalse(Config().holdsPad(rawFlags: leftCommand, hasTrackpad: true))
		XCTAssertFalse(Config(enabled: false).holdsPad(rawFlags: rightCommand, hasTrackpad: true))
	}

	func testEverythingIsAlwaysFirst() throws {
		var config = Config()
		let app = Layout(name: "App", bundleID: "a.b", buttonsEnabled: false)
		config.layouts = [app, .everything]
		XCTAssertEqual(try roundTrip(config).layouts.map(\.bundleID), [nil, "a.b"])
		config.layouts = [app]
		XCTAssertEqual(try roundTrip(config).layouts.map(\.bundleID), [nil, "a.b"])
		config.layouts = []
		XCTAssertEqual(try roundTrip(config).layouts.map(\.name), ["Everything"])
	}

	func testStrengthStopsAtTheSoftestAndStrongestRung() {
		XCTAssertEqual(Actuation.allCases.map { $0.adjusted(by: 0) }, [.soft, .weak, .clear, .strong])
		XCTAssertEqual(Actuation.allCases.map { $0.adjusted(by: 1) }, [.weak, .clear, .strong, .strong])
		XCTAssertEqual(Actuation.allCases.map { $0.adjusted(by: -2) }, [.soft, .soft, .soft, .weak])
	}

	func testVolumeSoundIsNeverHeardTwiceOrInSilence() {
		XCTAssertTrue(VolumeChange.level.needsSound(level: 0.5, isMuted: false, macPlaysSound: true))
		XCTAssertTrue(VolumeChange.keys.needsSound(level: 0.5, isMuted: false, macPlaysSound: false))
		XCTAssertTrue(VolumeChange.keys.needsSound(level: nil, isMuted: false, macPlaysSound: false))
		XCTAssertFalse(VolumeChange.keys.needsSound(level: 0.5, isMuted: false, macPlaysSound: true))
		XCTAssertFalse(VolumeChange.level.needsSound(level: 0, isMuted: false, macPlaysSound: false))
		XCTAssertFalse(VolumeChange.level.needsSound(level: 0.5, isMuted: true, macPlaysSound: false))
	}

	func testLayoutDecodingClamps() throws {
		let button = PadButton(title: "A", weight: 99)
		let tooMany = try roundTrip(Layout(buttons: Array(repeating: button, count: 12)))
		XCTAssertEqual(tooMany.buttons.count, 8)
		XCTAssertEqual(tooMany.buttons[0].weight, 3)
		XCTAssertEqual(try roundTrip(Layout(buttons: [PadButton(weight: -1)])).buttons[0].weight, 0.5)

		let none = try decodeLayout { $0["buttons"] = [Any]() }
		XCTAssertFalse(none.buttonsEnabled)
		XCTAssertThrowsError(try decodeLayout { $0["buttons"] = "odd" })
	}

	func testEmptyActivationKeyDecodesToDefault() throws {
		let key = try JSONDecoder().decode(ActivationKey.self, from: Data(#"{"keys":[]}"#.utf8))
		XCTAssertEqual(key.keys, [ModifierKey(kind: .command, side: .right)])

		var emptied = ActivationKey()
		emptied.keys = []
		XCTAssertFalse(emptied.matches(rawFlags: .max))
	}

	func testMatchesEachSide() {
		let bits: [(ModifierKind, left: UInt64, right: UInt64, aggregate: UInt64)] = [
			(.command, 0x8, 0x10, 0x100000), (.option, 0x20, 0x40, 0x80000), (.control, 0x1, 0x2000, 0x40000), (.shift, 0x2, 0x4, 0x20000),
		]
		for (kind, left, right, aggregate) in bits {
			func matches(_ side: KeySide, _ flags: UInt64) -> Bool { ActivationKey(keys: [ModifierKey(kind: kind, side: side)]).matches(rawFlags: flags) }
			let cases: [(flags: UInt64, left: Bool, right: Bool, either: Bool)] = [
				(aggregate | left, true, false, true), (aggregate | right, false, true, true), (aggregate | left | right, true, true, true),
				(aggregate, false, false, true), (0, false, false, false),
			]
			for expected in cases {
				XCTAssertEqual(matches(.left, expected.flags), expected.left, "\(kind) left \(expected.flags)")
				XCTAssertEqual(matches(.right, expected.flags), expected.right, "\(kind) right \(expected.flags)")
				XCTAssertEqual(matches(.either, expected.flags), expected.either, "\(kind) either \(expected.flags)")
			}
		}
	}

	func testMatchesFnAndCombinations() {
		for side in [KeySide.left, .right, .either] {
			XCTAssertTrue(ActivationKey(keys: [ModifierKey(kind: .fn, side: side)]).matches(rawFlags: 0x800000))
			XCTAssertFalse(ActivationKey(keys: [ModifierKey(kind: .fn, side: side)]).matches(rawFlags: 0x100010))
		}
		let both = ActivationKey(keys: [ModifierKey(kind: .command, side: .right), ModifierKey(kind: .shift, side: .left)])
		XCTAssertFalse(both.matches(rawFlags: 0x100010))
		XCTAssertTrue(both.matches(rawFlags: 0x120012))
		XCTAssertTrue(both.matches(rawFlags: 0x1A0032), "extra modifiers are allowed")
	}

	func testLayoutForFrontApp() {
		let ids = ["com.adobe", "com.adobe.Photoshop", "com.adobe.Photoshop.beta"]
		let config = Config(layouts: [.everything] + ids.map { Layout(name: $0, bundleID: $0) })
		func name(_ bundleID: String?) -> String { config.layout(forFrontApp: bundleID).name }

		XCTAssertEqual(name(nil), "Everything")
		XCTAssertEqual(name("com.apple.Safari"), "Everything")
		XCTAssertEqual(name("com.adobe.Photoshop"), "com.adobe.Photoshop")
		XCTAssertEqual(name("com.adobe.Photoshop.beta"), "com.adobe.Photoshop.beta", "exact beats prefix")
		XCTAssertEqual(name("com.adobe.Photoshop.2026"), "com.adobe.Photoshop", "longest prefix wins")
		XCTAssertEqual(name("com.adobeX"), "Everything")
	}
}
