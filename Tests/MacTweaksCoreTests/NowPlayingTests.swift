import XCTest
@testable import MacTweaksCore

final class NowPlayingTests: XCTestCase {
	private let song = Song(title: "One", artist: "Band", isPlaying: true)
	private let paused = Song(title: "One", artist: "Band", isPlaying: false)

	func testNotifications() {
		XCTAssertEqual(Song(notification: ["Player State": "Playing", "Name": "One", "Artist": "Band"]), song)
		XCTAssertEqual(Song(notification: ["Player State": "Paused", "Name": "One", "Artist": "Band"]), paused)
		XCTAssertEqual(Song(notification: ["Player State": "Playing", "Name": "Ad"]), Song(title: "Ad", artist: "", isPlaying: true))
		for info in [["Player State": "Stopped", "Name": "One"], ["Player State": "Playing"], ["Player State": "Playing", "Name": ""], ["Name": "One"], [:]] {
			XCTAssertNil(Song(notification: info))
		}
	}

	func testScriptAnswers() {
		XCTAssertEqual(PlayerAnswer(scriptOutput: "playing\nOne\nBand\n"), .song(song))
		XCTAssertEqual(PlayerAnswer(scriptOutput: "paused\nOne\nBand\n"), .song(paused))
		XCTAssertEqual(PlayerAnswer(scriptOutput: "playing\nerror\n\n"), .song(Song(title: "error", artist: "", isPlaying: true)))
		XCTAssertEqual(PlayerAnswer(scriptOutput: "error\n-1743\n"), .refused)
		for output in ["error\n-1728\n", "\n", "", "playing\n", "playing\n\nBand\n"] { XCTAssertEqual(PlayerAnswer(scriptOutput: output), .nothing) }
	}

	func testLengthAndPosition() throws {
		let date = Date(timeIntervalSince1970: 1000)
		let cover = try XCTUnwrap(URL(string: "https://i.scdn.co/image/ab"))
		let full = Song(title: "One", artist: "Band", isPlaying: true, duration: 200, position: .init(50, at: date), artwork: cover)
		XCTAssertEqual(PlayerAnswer(scriptOutput: "playing\nOne\nBand\n200000\n50000\nhttps://i.scdn.co/image/ab\n", at: date), .song(full))
		XCTAssertEqual(PlayerAnswer(scriptOutput: "playing\nOne\nBand\n\n\n\n", at: date), .song(song))

		let spotify = Song(notification: ["Player State": "Playing", "Name": "One", "Artist": "Band", "Duration": 200_000, "Playback Position": 50.0], at: date)
		XCTAssertEqual(spotify, Song(title: "One", artist: "Band", isPlaying: true, duration: 200, position: .init(50, at: date)))
		XCTAssertEqual(Song(notification: ["Player State": "Playing", "Name": "One", "Total Time": 200_000])?.duration, 200)
		XCTAssertNil(Song(notification: ["Player State": "Playing", "Name": "Radio", "Total Time": 0])?.duration)

		XCTAssertEqual(full.seconds(at: date + 10), 60)
		XCTAssertEqual(full.progress(at: date + 50), 0.5)
		XCTAssertEqual(full.progress(at: date + 500), 1, "never past the end")
		let paused = full.playing(false, at: date + 10)
		XCTAssertEqual(paused.seconds(at: date + 100), 60)
		XCTAssertEqual(paused.moved(to: 5, at: date).seconds(at: date + 100), 5)
		XCTAssertNil(song.progress(at: date))
	}

	func testNotificationsKeepWhatWasKnownAboutTheTrack() {
		let date = Date(timeIntervalSince1970: 1000)
		let old = Song(title: "One", artist: "Band", isPlaying: true, duration: 200, position: .init(50, at: date))
		XCTAssertEqual(paused.completed(from: old, at: date + 10), Song(title: "One", artist: "Band", isPlaying: false, duration: 200, position: .init(60, at: date + 10)))
		XCTAssertEqual(song.moved(to: 7, at: date).completed(from: old, at: date).seconds(at: date), 7)
		XCTAssertNil(song.completed(from: old, at: date + 300).position, "started again")
		let next = Song(title: "Two", artist: "Band", isPlaying: true)
		XCTAssertEqual(next.completed(from: old, at: date), next)
		XCTAssertEqual(next.completed(from: nil, at: date), next)
	}

	// MARK: Covers

	func testOnlySpotifyCoversAreDownloaded() throws {
		func allows(_ text: String) throws -> Bool { CoverDownload.allows(try XCTUnwrap(URL(string: text))) }
		for text in ["https://i.scdn.co/image/ab67", "https://I.SCDN.CO/a", "https://mosaic.scdn.co/640/a", "https://i.scdn.co:443/a"] { XCTAssertTrue(try allows(text), text) }
		for text in [
			"http://i.scdn.co/a", "https://scdn.co/a", "https://evilscdn.co/a", "https://i.scdn.co.example.com/a", "https://example.com/i.scdn.co", "https://i.scdn.co:8443/a",
			"https://user@i.scdn.co/a", "https://example.com#.scdn.co", "file:///i.scdn.co/a", "/image/ab67",
		] { XCTAssertFalse(try allows(text), text) }

		XCTAssertTrue(CoverDownload.allows(type: "image/jpeg", length: 90_000))
		XCTAssertTrue(CoverDownload.allows(type: "image/png", length: -1), "unknown until it is loaded")
		XCTAssertFalse(CoverDownload.allows(type: "image/jpeg", length: Int64(CoverDownload.maxBytes) + 1))
		for type in ["text/html", "image/svg+xml", nil] { XCTAssertFalse(CoverDownload.allows(type: type, length: 10)) }
	}

	private func pixels(_ colors: [(red: UInt8, green: UInt8, blue: UInt8, count: Int)]) -> [UInt8] {
		colors.flatMap { color in (0..<color.count).flatMap { _ in [color.red, color.green, color.blue, 255] } }
	}

	func testCoverColors() throws {
		func color(_ red: UInt8, _ green: UInt8, _ blue: UInt8) throws -> CoverColor { try XCTUnwrap(CoverColor(pixels: pixels([(red, green, blue, 10)]))) }
		let red = try color(220, 30, 30), green = try color(20, 160, 60), blue = try color(20, 30, 200), darkRed = try color(60, 5, 5)
		XCTAssertTrue(red.red > red.green && red.red > red.blue)
		XCTAssertTrue(green.green > green.red && green.green > green.blue)
		XCTAssertTrue(blue.blue > blue.red && blue.blue > blue.green)
		XCTAssertTrue(darkRed.red > darkRed.green)
		for color in [red, green, blue, darkRed] { XCTAssertGreaterThanOrEqual(color.contrast, 4.5) }

		let mixed = try XCTUnwrap(CoverColor(pixels: pixels([(220, 30, 30, 60), (20, 160, 60, 30), (250, 250, 250, 200)])))
		for channel in [\CoverColor.red, \.green, \.blue] { XCTAssertEqual(mixed[keyPath: channel], red[keyPath: channel], accuracy: 0.001, "one hue wins instead of a brown mix") }
		for grey: [UInt8] in [pixels([(0, 0, 0, 9)]), pixels([(128, 128, 128, 9)]), pixels([(255, 255, 255, 9)]), pixels([(120, 124, 121, 9)]), []] { XCTAssertNil(CoverColor(pixels: grey)) }
	}

	func testArtworkData() {
		XCTAssertEqual(PlayerAnswer.data(scriptOutput: "«data tdtaFFd80a»\n"), Data([0xFF, 0xD8, 0x0A]))
		for output in ["", "«data tdta»", "«data tdtaFFD»", "«data tdtaXY»", "missing value\n"] { XCTAssertNil(PlayerAnswer.data(scriptOutput: output)) }
	}

	func testLastStartedPlayerWins() {
		var playing = NowPlaying()
		XCTAssertNil(playing.song)

		playing.update("music", song: song)
		playing.update("spotify", song: paused)
		XCTAssertEqual(playing.player, "music")

		playing.update("spotify", song: song)
		XCTAssertEqual(playing.player, "spotify")

		playing.update("music", song: Song(title: "Two", artist: "Band", isPlaying: true))
		XCTAssertEqual(playing.player, "spotify", "the next track isn't a new start")

		playing.update("spotify", song: paused)
		XCTAssertEqual(playing.song, paused)

		playing.update("spotify", song: nil)
		XCTAssertEqual(playing.song?.title, "Two")

		playing.update("music", song: nil)
		XCTAssertNil(playing.player)
	}
}
