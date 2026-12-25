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

	// MARK: Other apps

	private let players = ["music", "spotify"]
	private let now = Date(timeIntervalSince1970: 1000)

	private func news(_ json: String) -> PlayerNews? { PlayerNews(line: Data(json.utf8), at: now) }

	func testHelperLines() throws {
		let line = #"{"app":"com.brave.Browser","playing":true,"title":" One ","artist":"Band","duration":200,"elapsed":50,"date":990,"rate":2,"cover":"ab","coverData":"/9g="}"#
		let full = try XCTUnwrap(news(line)), song = try XCTUnwrap(full.song)
		XCTAssertEqual(full.player, "com.brave.Browser")
		XCTAssertEqual(full.cover, Data([0xFF, 0xD8]))
		XCTAssertEqual(song, Song(title: "One", artist: "Band", isPlaying: true, duration: 200, position: .init(70, at: now, rate: 2), coverID: "ab"))
		XCTAssertEqual(song.seconds(at: now + 10), 90)
		XCTAssertEqual(song.seconds(at: now + 500), 200, "never past the end")
		XCTAssertEqual(song.playing(false, at: now + 10).seconds(at: now + 100), 90)
		XCTAssertEqual(song.moved(to: 5, at: now).seconds(at: now + 10), 25)

		let paused = try XCTUnwrap(news(#"{"app":"a","playing":false,"title":"One","duration":200,"elapsed":50,"date":10,"rate":0}"#)?.song)
		XCTAssertEqual(paused.artist, "")
		XCTAssertEqual(paused.seconds(at: now + 10), 50)
		XCTAssertEqual(paused.playing(true, at: now).seconds(at: now + 10), 60, "moves on right after a click on Play")
		XCTAssertEqual(news(#"{"app":"a","playing":true,"title":"One","duration":200,"elapsed":50,"date":2000}"#)?.song?.seconds(at: now), 50, "a date in the future")
	}

	func testHelperTellsThatNothingPlays() throws {
		let nothing = try XCTUnwrap(news("{}"))
		XCTAssertNil(nothing.player)
		XCTAssertNil(nothing.song)
		for title in [#""""#, #""  \n""#, "null"] {
			let news = try XCTUnwrap(news(#"{"app":"a","playing":true,"title":\#(title)}"#))
			XCTAssertEqual(news.player, "a")
			XCTAssertNil(news.song)
		}
	}

	func testLiveStreamsHaveNoProgress() throws {
		for length in ["", #""duration":0,"#, #""duration":-5,"#, #""duration":1e300,"#, #""duration":200,"live":true,"#] {
			let song = try XCTUnwrap(news(#"{"app":"a","playing":true,\#(length)"elapsed":50,"title":"News"}"#)?.song, length)
			XCTAssertNil(song.duration, length)
			XCTAssertNil(song.position, length)
			XCTAssertNil(song.progress(at: now), length)
		}
	}

	func testHelperLinesAreNotTrusted() throws {
		for line in [
			"", "{", "[]", "null", #"{"app":"a","title":"On"#, #"{"app":"","title":"One"}"#, #"{"app":"a\n","title":"One"}"#, #"{"app":"../a","title":"One"}"#, #"{"app":1,"title":"One"}"#,
			#"{"app":"a","title":["One"]}"#, #"{"app":"a","title":"One","duration":"200"}"#, #"{"app":"a","title":"One","duration":NaN}"#, #"{"app":"a","title":"One","elapsed":1e999}"#, #"{"app":"a","title":"One","coverData":"?"}"#,
		] { XCTAssertNil(news(line), line) }
		XCTAssertNil(PlayerNews(line: Data([0xFF, 0xFE, 0x00])))

		let long = try XCTUnwrap(news(#"{"app":"a","title":"\#(String(repeating: "x", count: 100_000))"}"#)?.song)
		XCTAssertEqual(long.title.count, 300)
		for numbers in [#""elapsed":-1e300,"date":-1e300,"rate":1e300"#, #""elapsed":1e300,"date":1e300,"rate":-1e300"#, #""elapsed":50,"date":-1e300,"rate":0"#] {
			let seconds = try XCTUnwrap(news(#"{"app":"a","playing":true,"title":"One","duration":200,\#(numbers)}"#)?.song?.seconds(at: now + 10))
			XCTAssertTrue((0...200).contains(seconds), numbers)
		}
		let large = Data(count: CoverDownload.maxBytes + 1).base64EncodedString()
		XCTAssertNil(try XCTUnwrap(news(#"{"app":"a","title":"One","cover":"ab","coverData":"\#(large)"}"#)).cover)
	}

	func testLinesFromAPipe() {
		var reader = LineReader()
		XCTAssertEqual(reader.lines(adding: Data("on".utf8)), [])
		XCTAssertEqual(reader.lines(adding: Data("e\n\ntwo\nthr".utf8)), [Data("one".utf8), Data("two".utf8)])
		XCTAssertEqual(reader.lines(adding: Data("ee\n".utf8)), [Data("three".utf8)])
		XCTAssertEqual(reader.lines(adding: Data(count: LineReader.maxBytes)), [])
		XCTAssertEqual(reader.lines(adding: Data(count: 1)), [])
		XCTAssertEqual(reader.lines(adding: Data("rest\nnext\n".utf8)), [Data("next".utf8)], "a line that is too long is dropped whole")
	}

	func testBrowserAndPlayersTakeTurns() throws {
		let video = try XCTUnwrap(news(#"{"app":"brave","playing":true,"title":"Video"}"#)), pausedVideo = try XCTUnwrap(news(#"{"app":"brave","title":"Video"}"#))
		let spotifyNews = try XCTUnwrap(news(#"{"app":"spotify","playing":true,"title":"From the helper"}"#))
		var playing = NowPlaying()
		func follow(_ news: PlayerNews) { playing.follow(news, besides: players) }

		playing.update("spotify", song: paused)
		follow(video)
		XCTAssertEqual(playing.player, "brave", "Spotify paused, video started")

		follow(pausedVideo)
		XCTAssertEqual(playing.song, pausedVideo.song, "paused, and macOS still names it")

		playing.update("spotify", song: song)
		XCTAssertEqual(playing.player, "spotify", "video paused, Spotify started")
		follow(spotifyNews)
		XCTAssertEqual(playing.song, song, "Spotify tells its songs itself")
		XCTAssertNil(playing.song(of: "brave"))

		follow(video)
		follow(.nothing)
		XCTAssertEqual(playing.player, "spotify", "tab closed or browser quit")
		XCTAssertEqual(playing.song, song)

		follow(video)
		follow(try XCTUnwrap(news(#"{"app":"safari","playing":true,"title":"Other"}"#)))
		XCTAssertEqual(playing.player, "safari")
		XCTAssertNil(playing.song(of: "brave"), "macOS names one app at a time")

		follow(try XCTUnwrap(news(#"{"app":"safari","playing":true,"title":""}"#)))
		XCTAssertEqual(playing.player, "spotify", "no title, no song")
	}
}
