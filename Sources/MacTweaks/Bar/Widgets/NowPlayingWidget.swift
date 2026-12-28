import AppKit
import MacTweaksCore
import Observation
import SwiftUI

@MainActor
final class NowPlayingWidget: BarWidget {
	let kind = WidgetKind.nowPlaying
	let clickOpensCard = true
	var tile: AnyView { AnyView(NowPlayingTile(players: players)) }
	var card: AnyView { AnyView(NowPlayingCard(players: players, volume: volume)) }

	var value: String {
		guard let song = players.current.song else { return players.emptyText }

		return [song.title, song.artist, song.isPlaying ? "" : "paused"].filter { !$0.isEmpty }.joined(separator: ", ")
	}

	private let players: Players
	private let volume = OutputVolume()

	init(folder: URL) { players = Players() }

	/// For pictures of the widget. Asks no player.
	init(sample song: Song, cover: CGImage?) { players = Players(sample: song, cover: cover.map(Cover.init)) }

	func start() { players.start() }

	func stop() {
		players.stop()
		volume.stop()
	}

	func controls(in size: CGSize) -> [TileControl] {
		let song = players.current.song
		return TileLayout(size: size, hasSong: song != nil).buttons.map { button, frame in
			TileControl(id: button.rawValue, title: button.title(for: song), frame: frame) { [players] in players.press(button) }
		}
	}
}

private enum PlayerButton: String {
	case previous, play, next

	var key: MediaKey {
		switch self {
		case .previous: .previous
		case .play: .play
		case .next: .next
		}
	}

	/// The same words in Music's and Spotify's dictionaries.
	var command: String {
		switch self {
		case .previous: "previous track"
		case .play: "playpause"
		case .next: "next track"
		}
	}

	func title(for song: Song?) -> String {
		switch self {
		case .previous: "Previous"
		case .play: song.map { $0.isPlaying ? "Pause" : "Play" } ?? "Play"
		case .next: "Next"
		}
	}

	func symbol(for song: Song?) -> String {
		switch self {
		case .previous: "backward.fill"
		case .play: song?.isPlaying == true ? "pause.fill" : "play.fill"
		case .next: "forward.fill"
		}
	}
}

// MARK: Players

/// Follows the songs of Music and Spotify by their own news and scripts, and those of all other apps through the helper.
@MainActor
@Observable
private final class Players {
	static let music = "com.apple.Music"
	static let spotify = "com.spotify.client"
	private static let notifications = [
		Notification.Name("com.apple.Music.playerInfo"): music,
		Notification.Name("com.spotify.client.PlaybackStateChanged"): spotify,
	]
	/// Players tell about every change, except when someone jumps within a song in Music.
	private static let answerLifetime = 30.0
	private static let coverLimit = 20

	private(set) var current = NowPlaying() { didSet { loadCover() } }
	/// Players macOS doesn't let us ask.
	private(set) var refused: Set<String> = []
	/// Of the current song.
	private(set) var cover: Cover?
	/// Between `start` and `stop`, so while someone can see it.
	private(set) var isRunning = false

	@ObservationIgnored private let keys = KeyPoster()
	@ObservationIgnored private var isListening = false
	@ObservationIgnored private var helper: PlaybackHelper?
	/// The last picture from the helper.
	@ObservationIgnored private var sentCover: (id: String, data: Data)?
	/// Players with a script under way. The first one waits as long as the permission question is open.
	@ObservationIgnored private var asking: Set<String> = []
	/// Players with news since they were last asked.
	@ObservationIgnored private var changed: Set<String> = []
	@ObservationIgnored private var answered: [String: Date] = [:]
	@ObservationIgnored private var icons: [String: NSImage] = [:]
	@ObservationIgnored private var coverKey: String?
	@ObservationIgnored private var coverTask: Task<Void, Never>?
	/// Newest last.
	@ObservationIgnored private var covers: [(key: String, cover: Cover)] = []

	init() {}

	init(sample: Song, cover: Cover?) {
		_current.update(Self.music, song: sample)
		_cover = cover
	}

	deinit {
		DistributedNotificationCenter.default().removeObserver(self)
		NSWorkspace.shared.notificationCenter.removeObserver(self)
	}

	var emptyText: String { refused.isEmpty ? "Nothing playing" : "No access" }

	func start() {
		guard !isRunning else { return }

		isRunning = true
		listen()
		// macOS doesn't promise its private news, so look again each time the Dock opens.
		helper?.readAgain()
		for player in Seek.players {
			if !Self.isOpen(player) { forget(player) } else if needsAnswer(from: player) { ask(player) }
		}
		// A cover that couldn't be loaded gets another chance.
		if cover == nil, coverTask == nil { coverKey = nil }
		loadCover()
	}

	func stop() { isRunning = false }

	/// Goes on while the Dock is hidden, so it opens with the right song and cover, and nothing swaps a moment later. It only costs something when a song changes.
	private func listen() {
		guard !isListening else { return }

		isListening = true
		let center = DistributedNotificationCenter.default()
		// By default these wait until the app is active, which a menu bar app hardly ever is.
		for name in Self.notifications.keys { center.addObserver(self, selector: #selector(playbackChanged), name: name, object: nil, suspensionBehavior: .deliverImmediately) }
		NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appQuit), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
		helper = PlaybackHelper { [weak self] in self?.take($0) }
	}

	func icon(of player: String) -> NSImage? {
		if let icon = icons[player] { return icon }
		guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player) else { return nil }

		let icon = NSWorkspace.shared.icon(forFile: url.path)
		icons[player] = icon
		return icon
	}

	// MARK: Control

	func press(_ button: PlayerButton) {
		// Keys reach every player, also those that can't tell their song.
		guard let player = current.player, let song = current.song, !refused.contains(player), Self.isOpen(player) || !Seek.players.contains(player) else { return keys.press(button.key) }

		// Shows at once, and the player's notification or the helper puts it right.
		if button == .play { current.update(player, song: song.playing(!song.isPlaying, at: .now)) }
		guard Seek.players.contains(player) else {
			keys.press(button.key)
			helper?.readAgain()
			return
		}

		tell(player, to: button.command, asksAfter: button != .play)
	}

	func seek(to seconds: Double) {
		guard let player = current.player, let song = current.song else { return }

		current.update(player, song: song.moved(to: seconds, at: .now))
		guard Seek.players.contains(player) else { helper?.seek(to: seconds); return }

		tell(player, to: "set player position to \(String(format: "%.1f", seconds))", asksAfter: true)
	}

	private func tell(_ player: String, to command: String, asksAfter: Bool) {
		Task {
			let isDone = await Self.run("tell application id \"\(player)\" to \(command)", for: player) != nil
			if asksAfter || !isDone { ask(player) }
		}
	}

	// MARK: Songs

	@objc private func playbackChanged(_ notification: Notification) {
		guard let player = Self.notifications[notification.name] else { return }

		let song = Self.isOpen(player) ? notification.userInfo.flatMap { Song(notification: $0) }?.completed(from: current.song(of: player), at: .now) : nil
		current.update(player, song: song)
		let isIncomplete = song.map { $0.duration == nil || $0.position == nil || player == Self.spotify && $0.artwork == nil } ?? false
		guard asking.contains(player) || isIncomplete && !refused.contains(player) else { return }

		ask(player)
	}

	@objc private func appQuit(_ notification: Notification) {
		let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
		if let player = app?.bundleIdentifier { forget(player) }
	}

	private func take(_ news: PlayerNews) {
		if let id = news.song?.coverID, let data = news.cover { sentCover = (id, data) }
		current.follow(news, besides: Seek.players)
	}

	private func forget(_ player: String) {
		answered[player] = nil
		if refused.contains(player) { refused.remove(player) }
		if current.song(of: player) != nil { current.update(player, song: nil) }
	}

	private func needsAnswer(from player: String) -> Bool {
		guard !changed.contains(player), let date = answered[player] else { return true }
		return Date.now.timeIntervalSince(date) > Self.answerLifetime
	}

	private func ask(_ player: String) {
		guard asking.insert(player).inserted else {
			changed.insert(player)
			return
		}

		changed.remove(player)
		Task {
			let output = await Self.run(Self.songScript(for: player), for: player)
			asking.remove(player)
			guard Self.isOpen(player) else { return }
			// The answer may be older than the news.
			guard !changed.contains(player) else { return ask(player) }
			guard let output else { return }

			answered[player] = .now
			take(PlayerAnswer(scriptOutput: output), from: player)
		}
	}

	private func take(_ answer: PlayerAnswer, from player: String) {
		if answer == .refused { refused.insert(player) } else { refused.remove(player) }
		switch answer {
		case .song(let song): current.update(player, song: song)
		case .nothing: current.update(player, song: nil)
		// Notifications still tell the song.
		case .refused: break
		}
	}

	private static func isOpen(_ player: String) -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: player).isEmpty }

	/// Whole ms, because AppleScript writes fractions the way the Mac's region does. Spotify gives the length in ms, Music in seconds.
	private static func songScript(for player: String) -> String {
		"""
		try
			tell application id "\(player)"
				if player state is stopped then return ""
				set playback to "paused"
				if player state is playing then set playback to "playing"
				set {songLength, songPlace, songCover} to {"", "", ""}
				try
					set songLength to ((duration of current track) * \(player == spotify ? 1 : 1000)) as integer
				end try
				try
					set songPlace to (player position * 1000) as integer
				end try
				\(player == spotify ? "try\nset songCover to artwork url of current track\nend try" : "")
				return playback & linefeed & (name of current track) & linefeed & (artist of current track) & linefeed & songLength & linefeed & songPlace & linefeed & songCover
			end tell
		on error number code
			return "error" & linefeed & code
		end try
		"""
	}

	/// The running check inside the script keeps `tell` from launching a player that quit a moment ago.
	private static func run(_ script: String, for player: String) async -> String? {
		let script = "if application id \"\(player)\" is not running then return \"\"\n" + script
		return await withCheckedContinuation { continuation in
			DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: Tool.output(of: "/usr/bin/osascript", ["-e", script])) }
		}
	}

	// MARK: Covers

	private func loadCover() {
		guard isListening else { return }

		let (player, song) = (current.player, current.song)
		let key = song.flatMap { song in
			let name = "\(song.title)\n\(song.artist)"
			return song.artwork?.absoluteString ?? song.coverID.map { "\(player ?? "")\n\(name)\n\($0)" } ?? (player == Self.music ? name : nil)
		}
		guard key != coverKey else { return }

		coverTask?.cancel()
		(coverTask, coverKey) = (nil, key)
		let known = covers.first { $0.key == key }?.cover
		if known != nil || cover != nil { cover = known }
		guard known == nil, let key, player != Self.music || !refused.contains(Self.music) else { return }

		let sent = sentCover.flatMap { $0.id == song?.coverID ? $0.data : nil }
		coverTask = Task {
			let data = if let url = song?.artwork { await CoverLoader.shared.data(from: url) } else if player == Self.music { await Self.musicArtwork() } else { sent }
			let new = await Task.detached { data.flatMap(Cover.init) }.value
			guard !Task.isCancelled else { return }

			(coverTask, cover) = (nil, new)
			if let new { covers = (covers + [(key, new)]).suffix(Self.coverLimit) }
		}
	}

	private static func musicArtwork() async -> Data? {
		let output = await run("tell application id \"\(music)\" to return raw data of artwork 1 of current track", for: music)
		return await Task.detached { output.flatMap(PlayerAnswer.data) }.value
	}
}

/// Runs the library that asks macOS what is playing. macOS answers only its own programs, and perl is one that can load a library.
@MainActor
private final class PlaybackHelper {
	private static let library = Bundle.main.privateFrameworksURL?.appending(path: "PlaybackHelper.dylib")
	/// The path is an argument, never part of the script. `-T` wants it checked, and a full path is all there is to check.
	private static let script = """
		my ($path) = $ARGV[0] =~ m{^(/.+)$}s or exit 1;
		my $library = DynaLoader::dl_load_file($path, 0) or exit 1;
		my $symbol = DynaLoader::dl_find_symbol($library, "run") or exit 1;
		DynaLoader::dl_install_xsub("main::run", $symbol);
		main::run();
		"""
	/// Seconds before each new try after it ended by itself.
	private static let retryWaits = [2, 10, 60]
	/// A helper that told something and lasted this long worked, so the next one gets all tries again. One that keeps ending sooner still stops after the last wait.
	private static let goodRun = 60.0

	private let onNews: @MainActor (PlayerNews) -> Void
	private var input: FileHandle?
	private var retries = 0
	private var started = Date.distantPast
	private var hasNews = false

	/// Nil when the library is missing, as after `swift build`, or still marked as downloaded: macOS may refuse to load it into perl then, with a warning at each try.
	init?(onNews: @escaping @MainActor (PlayerNews) -> Void) {
		guard let library = Self.library, FileManager.default.fileExists(atPath: library.path), !Self.isQuarantined(library) else { return nil }

		self.onNews = onNews
		start(library)
	}

	private static func isQuarantined(_ file: URL) -> Bool { getxattr(file.path, "com.apple.quarantine", nil, 0, 0, 0) >= 0 }

	/// The helper ends when its input closes.
	deinit { try? input?.close() }

	func seek(to seconds: Double) { send("seek \(seconds)") }

	/// For when an app doesn't follow a key, because then there is no news.
	func readAgain() { send("read") }

	private func send(_ command: String) { try? input?.write(contentsOf: Data("\(command)\n".utf8)) }

	private func start(_ library: URL) {
		let (process, input, output) = (Process(), Pipe(), Pipe())
		process.executableURL = URL(filePath: "/usr/bin/perl")
		process.arguments = ["-T", "-MDynaLoader", "-e", Self.script, library.path]
		process.environment = [:]
		process.standardInput = input
		process.standardOutput = output
		process.standardError = FileHandle.nullDevice
		process.terminationHandler = { [weak self] _ in DispatchQueue.main.async { self?.ended(library) } }
		// Writing to a helper that just died must not end MacTweaks.
		_ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)

		guard (try? process.run()) != nil else { return ended(library) }

		self.input = input.fileHandleForWriting
		(started, hasNews) = (.now, false)
		DispatchQueue(label: "app.mactweaks.playback-helper").async { [weak self] in
			var reader = LineReader()
			while case let data = output.fileHandleForReading.availableData, !data.isEmpty {
				for news in reader.lines(adding: data).compactMap({ PlayerNews(line: $0) }) { DispatchQueue.main.async { self?.took(news) } }
			}
		}
	}

	private func took(_ news: PlayerNews) {
		hasNews = true
		onNews(news)
	}

	private func ended(_ library: URL) {
		input = nil
		onNews(.nothing)
		if hasNews, Date.now.timeIntervalSince(started) > Self.goodRun { retries = 0 }
		guard retries < Self.retryWaits.count else { return }

		let wait = Self.retryWaits[retries]
		retries += 1
		Task { [weak self] in
			try? await Task.sleep(for: .seconds(wait))
			self?.start(library)
		}
	}
}

private struct Cover: @unchecked Sendable { // a CGImage never changes
	/// Enough for the card on a Retina display, and all that is ever drawn of a huge picture.
	private static let maxSide = 256
	private static let sampleSide = 24

	let image: CGImage
	/// Nil for a grey cover.
	let color: CoverColor?

	init(image: CGImage) {
		self.image = image
		color = Self.color(of: image)
	}

	init?(data: Data) {
		let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: Self.maxSide] as CFDictionary
		guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }

		self.init(image: image)
	}

	private static func color(of image: CGImage) -> CoverColor? {
		var pixels = [UInt8](repeating: 0, count: sampleSide * sampleSide * 4)
		let isDrawn = pixels.withUnsafeMutableBytes { buffer in
			let context = CGContext(
				data: buffer.baseAddress, width: sampleSide, height: sampleSide, bitsPerComponent: 8, bytesPerRow: sampleSide * 4,
				space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
			)
			context?.draw(image, in: CGRect(x: 0, y: 0, width: sampleSide, height: sampleSide))
			return context != nil
		}
		return isDrawn ? CoverColor(pixels: pixels) : nil
	}
}

/// Loads covers from Spotify's image servers and nothing else. This is the only place where MacTweaks uses the internet.
private final class CoverLoader: NSObject, URLSessionTaskDelegate {
	static let shared = CoverLoader()
	private static let timeout = 10.0

	private lazy var session: URLSession = {
		let configuration = URLSessionConfiguration.ephemeral
		configuration.httpShouldSetCookies = false
		configuration.httpCookieAcceptPolicy = .never
		configuration.httpCookieStorage = nil
		configuration.urlCredentialStorage = nil
		configuration.urlCache = nil
		configuration.timeoutIntervalForRequest = Self.timeout
		configuration.timeoutIntervalForResource = Self.timeout
		return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
	}()

	/// Nil when anything is not as it should be. The widget then shows the player's icon.
	func data(from url: URL) async -> Data? {
		guard CoverDownload.allows(url), let (bytes, response) = try? await session.bytes(from: url) else { return nil }

		defer { bytes.task.cancel() }
		guard (response as? HTTPURLResponse)?.statusCode == 200, CoverDownload.allows(type: response.mimeType, length: response.expectedContentLength) else { return nil }

		var data = Data()
		do {
			for try await byte in bytes {
				data.append(byte)
				guard data.count <= CoverDownload.maxBytes else { return nil }
			}
		} catch {
			return nil
		}
		return data
	}

	func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? {
		request.url.map(CoverDownload.allows) == true ? request : nil
	}
}

// MARK: Volume

/// The level of the current output while the card is open.
@MainActor
@Observable
private final class OutputVolume {
	struct State: Equatable {
		/// Nil when the output has no volume of its own.
		var level: Double?
		var isMuted = false
		var output: OutputDevice?
	}

	private(set) var state = State()

	@ObservationIgnored private let source = VolumeSource()
	@ObservationIgnored private var isRunning = false
	@ObservationIgnored private var isDragging = false

	func start() {
		guard !isRunning else { return }

		isRunning = true
		source.start { [weak self] in self?.take($0) }
	}

	func stop() {
		guard isRunning else { return }

		(isRunning, isDragging) = (false, false)
		source.stop()
	}

	func set(_ level: Double, isDone: Bool) {
		isDragging = !isDone
		state.level = level
		source.set(level)
		if isDone { source.read { [weak self] in self?.take($0) } }
	}

	private func take(_ new: State) {
		guard isRunning else { return }

		var new = new
		// What was read lags behind the finger and would pull the bar back.
		if isDragging, new.output == state.output { new.level = state.level }
		if new != state { state = new }
	}
}

/// All calls to Core Audio, which can take a while, for example with Bluetooth. Everything runs in order on its queue.
private final class VolumeSource: @unchecked Sendable {
	private let queue = DispatchQueue(label: "app.mactweaks.now-playing-volume", qos: .userInitiated)
	private let watcher = Volume.Watcher() // on the queue
	private lazy var levels = LevelControl(queue: queue, read: Volume.level) { Volume.set($0); return true } // main thread

	/// `onChange` gets the state now and after each change, on the main thread.
	func start(onChange: @escaping @MainActor (OutputVolume.State) -> Void) {
		queue.async { [self] in
			watcher.start { [weak self] in self?.read(onChange) }
			read(onChange)
		}
	}

	func stop() { queue.async { [self] in watcher.stop() } }

	func set(_ level: Double) { levels.set(level) }

	func read(_ completion: @escaping @MainActor (OutputVolume.State) -> Void) {
		queue.async { [self] in
			let output = Volume.output
			watcher.follow(output)
			let state = OutputVolume.State(level: Volume.level(), isMuted: Volume.isMuted, output: Volume.outputs().first { $0.id == output })
			DispatchQueue.main.async { completion(state) }
		}
	}
}

// MARK: Shared looks

extension Players {
	private static let defaultColor = Color(red: 229 / 255, green: 99 / 255, blue: 107 / 255)

	/// Changes with the picture, for the fade between two.
	fileprivate var coverID: ObjectIdentifier? { cover.map { ObjectIdentifier($0.image) } }

	/// From the cover, and always light enough for dark symbols on it.
	fileprivate var accent: Color { cover?.color.map { Color(red: $0.red, green: $0.green, blue: $0.blue) } ?? Self.defaultColor }
}

/// Calls its content again each second while the song plays and someone can see it.
private struct SongClock<Content: View>: View {
	let players: Players
	@ViewBuilder let content: (Date) -> Content

	var body: some View {
		if players.isRunning, let song = players.current.song, song.isPlaying, let position = song.position {
			TimelineView(.periodic(from: position.date - position.seconds.truncatingRemainder(dividingBy: 1), by: 1)) { content($0.date) }
		} else {
			content(.now)
		}
	}
}

private let coverFade = Animation.easeInOut(duration: 0.2)

/// The cover, or the player's icon on a dark square.
private struct CoverView: View {
	private static let cornerShare = 0.2 / 0.84
	private static let symbolShare = 0.5
	private static let iconShare = 0.7

	let players: Players
	let side: CGFloat

	var body: some View {
		ZStack {
			WidgetPalette.track

			if let cover = players.cover {
				Image(decorative: cover.image, scale: 1).resizable().scaledToFill().id(players.coverID).transition(.opacity)
			} else if let icon = players.current.player.flatMap(players.icon) {
				Image(nsImage: icon).resizable().scaledToFit().frame(width: side * Self.iconShare, height: side * Self.iconShare)
			} else {
				Image(systemName: WidgetKind.nowPlaying.symbol).font(.system(size: side * Self.symbolShare, weight: .semibold)).foregroundStyle(players.accent)
			}
		}
		.frame(width: side, height: side)
		.clipShape(.rect(cornerRadius: side * Self.cornerShare, style: .continuous))
		.animation(coverFade, value: players.coverID)
		.accessibilityHidden(true)
	}
}

// MARK: Tile

/// Where the parts of the tile are, for drawing and for clicks.
private struct TileLayout {
	/// Of the buttons beside the play button, as a share of the tile's height.
	static let sideWidth = 0.44

	let cover: CGRect
	let text: CGRect
	/// From left to right.
	let buttons: [(button: PlayerButton, frame: CGRect)]

	init(size: CGSize, hasSong: Bool) {
		let height = size.height
		func centered(x: CGFloat, width: CGFloat, height: CGFloat) -> CGRect { CGRect(x: x, y: (size.height - height) / 2, width: width, height: height) }
		cover = centered(x: height * 0.08, width: height * 0.84, height: height * 0.84)

		let (playWidth, sideWidth) = (height * PlayRing.share, height * Self.sideWidth)
		var buttons: [(PlayerButton, CGRect)] = []
		var right = size.width - height * (hasSong ? 0.04 : 0.06)
		for (button, width) in [(PlayerButton.next, sideWidth), (.play, playWidth), (.previous, sideWidth)] where hasSong || button == .play {
			right -= width
			buttons.insert((button, centered(x: right, width: width, height: button == .play ? width : height * 0.84)), at: 0)
		}
		self.buttons = buttons
		let left = cover.maxX + height * 0.12
		text = CGRect(x: left, y: 0, width: max(0, right - height * 0.04 - left), height: height)
	}
}

extension View {
	fileprivate func place(in frame: CGRect, alignment: Alignment = .center) -> some View {
		self.frame(width: frame.width, height: frame.height, alignment: alignment).position(x: frame.midX, y: frame.midY)
	}
}

private struct NowPlayingTile: View {
	private static let tint = 0.42

	let players: Players

	@Environment(\.tileSize) private var size

	var body: some View {
		let song = players.current.song
		let layout = TileLayout(size: size, hasSong: song != nil)

		ZStack {
			CoverView(players: players, side: layout.cover.width).place(in: layout.cover)

			TileTexts(title: song?.title ?? players.emptyText, artist: song?.artist ?? "").place(in: layout.text, alignment: .leading)

			ForEach(layout.buttons, id: \.button) { button, frame in TileButton(players: players, button: button).place(in: frame) }
		}
		.background { LinearGradient(colors: [players.accent.opacity(song == nil ? 0 : Self.tint), .clear], startPoint: .leading, endPoint: UnitPoint(x: 0.75, y: 0.5)).animation(coverFade, value: players.coverID) }
	}
}

private struct TileTexts: View {
	let title: String
	let artist: String

	@Environment(\.tileSize) private var size

	var body: some View {
		VStack(alignment: .leading, spacing: 0) {
			Text(title).font(TileText.large(size))
			if !artist.isEmpty, TileText.hasTwoLines(size) { Text(artist).font(TileText.small(size)).fontWeight(.medium).foregroundStyle(WidgetPalette.secondary) }
		}
		.lineLimit(1)
	}
}

private struct TileButton: View {
	private static let pressedScale = 0.92
	/// Of the button's width, which ends at the ring. Leaves a gap to the ring and to the text.
	private static let circle = 0.82
	private static let symbol = 0.4

	let players: Players
	let button: PlayerButton

	@Environment(\.tileSize) private var size
	@Environment(\.hoveredControl) private var hovered
	@Environment(\.pressedControl) private var pressed
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	var body: some View {
		let symbol = button.symbol(for: players.current.song)
		let isHovered = hovered == button.rawValue

		Group {
			if button == .play {
				PlayRing(players: players, symbol: symbol, isHovered: isHovered, side: size.height * PlayRing.share)
			} else {
				let circle = size.height * TileLayout.sideWidth * Self.circle
				Image(systemName: symbol)
					.font(.system(size: size.height * TileLayout.sideWidth * Self.symbol, weight: .bold))
					.frame(width: circle, height: circle)
					.background { HoverLight(opacity: isHovered ? Look.hoverOpacity : 0, shape: Circle()) }
			}
		}
		.scaleEffect(pressed == button.rawValue && !reduceMotion ? Self.pressedScale : 1)
	}
}

/// Play or pause, with the song's progress around it.
private struct PlayRing: View {
	/// Of the tile's height. The circle inside has 0.7.
	static let share = 0.9
	private static let circle = 0.7 / share
	private static let line = 0.055 / share
	private static let trackOpacity = 0.25

	let players: Players
	let symbol: String
	let isHovered: Bool
	let side: CGFloat

	var body: some View {
		let (accent, line) = (players.accent, side * Self.line)
		let hover = Look.hover(on: accent)

		ZStack {
			Circle().fill(accent).animation(coverFade, value: players.coverID)
				.overlay { HoverLight(color: hover.color, opacity: isHovered ? hover.opacity : 0, shape: Circle()) }
				.frame(width: side * Self.circle, height: side * Self.circle)

			Image(systemName: symbol).font(.system(size: side * 0.34, weight: .bold)).foregroundStyle(WidgetPalette.background)

			if players.current.song != nil {
				Circle().inset(by: line / 2).stroke(accent.opacity(Self.trackOpacity), lineWidth: line)

				SongClock(players: players) { date in
					if let progress = players.current.song?.progress(at: date) {
						Circle().inset(by: line / 2).trim(from: 0, to: progress).stroke(accent, style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90))
					}
				}
			}
		}
		.frame(width: side, height: side)
	}
}

// MARK: Card

private struct NowPlayingCard: View {
	private static let width = 290.0
	private static let coverSide = 74.0
	private static let tint = 0.5

	let players: Players
	let volume: OutputVolume

	var body: some View {
		let song = players.current.song

		VStack(spacing: 14) {
			HStack(spacing: 12) {
				CoverView(players: players, side: Self.coverSide)

				VStack(alignment: .leading, spacing: 3) {
					Text(song?.title ?? players.emptyText).font(.system(size: 15, weight: .semibold)).lineLimit(2).accessibilityAddTraits(.isHeader)
					if let song, !song.artist.isEmpty { Text(song.artist).font(.system(size: 13, weight: .medium)).foregroundStyle(WidgetPalette.secondary).lineLimit(1) }
					if let output = volume.state.output { Label(output.name, systemImage: "hifispeaker.fill").font(.system(size: 11)).foregroundStyle(WidgetPalette.secondary).lineLimit(1).accessibilityLabel("Output: \(output.name)") }
				}
				.frame(maxWidth: .infinity, alignment: .leading)
			}

			if let song, let duration = song.duration, song.position != nil, !players.refused.contains(players.current.player ?? "") {
				SeekBar(players: players, duration: duration).id("\(song.title)\n\(song.artist)")
			}

			HStack(spacing: 20) {
				if song != nil { button(.previous) }

				button(.play)

				if song != nil { button(.next) }
			}

			if let level = volume.state.level { volumeRow(level) }

			if !players.refused.isEmpty { AutomationHint(players: players.refused) }
		}
		.padding(14)
		.frame(width: Self.width)
		.foregroundStyle(.white)
		.background(LinearGradient(colors: [players.accent.opacity(Self.tint), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.8)))
		.onAppear(perform: volume.start)
		.onDisappear(perform: volume.stop)
	}

	private func button(_ button: PlayerButton) -> some View {
		let song = players.current.song
		return Button(button.title(for: song), systemImage: button.symbol(for: song)) { players.press(button) }
			.buttonStyle(RoundStyle(side: button == .play ? 50 : 38, fill: button == .play ? players.accent : nil))
			.help(button.title(for: song))
	}

	private func volumeRow(_ level: Double) -> some View {
		HStack(spacing: 8) {
			Image(systemName: volume.state.isMuted ? "speaker.slash.fill" : "speaker.fill").frame(width: 18)

			DragBar(title: "Volume", value: level, valueText: "\(Int((level * 100).rounded())) percent", tint: .white.opacity(volume.state.isMuted ? 0.4 : 0.9), onChange: volume.set)

			Image(systemName: "speaker.wave.3.fill").frame(width: 18)
		}
		.font(.system(size: 11))
		.foregroundStyle(WidgetPalette.secondary)
	}
}

private struct SeekBar: View {
	let players: Players
	let duration: Double

	/// Where the finger is, from 0 to 1.
	@State private var dragged: Double?

	var body: some View {
		SongClock(players: players) { date in
			let progress = dragged ?? players.current.song?.progress(at: date) ?? 0
			// Whole seconds, so both times change together.
			let elapsed = (progress * duration).rounded(.down)

			VStack(spacing: 2) {
				DragBar(title: "Position", value: progress, valueText: "\(text(elapsed)) of \(text(duration))", tint: players.accent) { value, isDone in
					dragged = isDone ? nil : value
					if isDone { players.seek(to: value * duration) }
				}

				HStack {
					Text(text(elapsed))
					Spacer()
					Text("-\(text(duration.rounded(.down) - elapsed))")
				}
				.font(.system(size: 11, weight: .medium))
				.monospacedDigit()
				.foregroundStyle(WidgetPalette.secondary)
				.accessibilityHidden(true)
			}
		}
	}

	private func text(_ seconds: Double) -> String { Duration.seconds(max(0, seconds)).formatted(.time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond)) }
}

/// A slider in the card's look. The system's own turns grey in a window that never has the keyboard.
private struct DragBar: View {
	private static let height = 6.0
	private static let touchHeight = 16.0

	let title: String
	/// From 0 to 1.
	let value: Double
	let valueText: String
	let tint: Color
	/// The new value, and whether the finger let go.
	let onChange: (Double, Bool) -> Void

	var body: some View {
		GeometryReader { proxy in
			Capsule()
				.fill(WidgetPalette.button)
				.overlay(alignment: .leading) { Rectangle().fill(tint).frame(width: proxy.size.width * min(max(value, 0), 1)) }
				.clipShape(.capsule)
				.frame(height: Self.height)
				.frame(maxHeight: .infinity)
				.contentShape(.rect)
				.gesture(DragGesture(minimumDistance: 0).onChanged { onChange(share($0, proxy), false) }.onEnded { onChange(share($0, proxy), true) })
		}
		.frame(height: Self.touchHeight)
		.accessibilityRepresentation {
			Slider(value: Binding { value } set: { onChange($0, true) }, in: 0...1) { Text(title) }.accessibilityValue(valueText)
		}
	}

	private func share(_ drag: DragGesture.Value, _ proxy: GeometryProxy) -> Double { min(max(drag.location.x / max(proxy.size.width, 1), 0), 1) }
}

private struct RoundStyle: ButtonStyle {
	let side: CGFloat
	/// Nil for the quiet look.
	let fill: Color?

	func makeBody(configuration: Configuration) -> some View {
		configuration.label
			.labelStyle(.iconOnly)
			.font(.system(size: side * 0.38, weight: .bold))
			.foregroundStyle(fill == nil ? .white : WidgetPalette.background)
			.frame(width: side, height: side)
			.modifier(ButtonFeedback(isPressed: configuration.isPressed, fill: fill ?? WidgetPalette.track, shape: Circle()))
	}
}

private struct CapsuleStyle: ButtonStyle {
	func makeBody(configuration: Configuration) -> some View {
		configuration.label
			.font(.system(size: 12, weight: .semibold))
			.padding(.horizontal, 12)
			.frame(height: 26)
			.modifier(ButtonFeedback(isPressed: configuration.isPressed, fill: WidgetPalette.track, shape: Capsule()))
	}
}

/// Lighter under the pointer, smaller while pressed.
private struct ButtonFeedback<S: SwiftUI.Shape>: ViewModifier {
	let isPressed: Bool
	let fill: Color
	let shape: S

	@State private var isHovered = false
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	func body(content: Content) -> some View {
		content
			.background { shape.fill(fill).overlay { shape.fill(.white.opacity(isHovered || isPressed ? 0.12 : 0)) } }
			.contentShape(shape)
			.scaleEffect(isPressed && !reduceMotion ? 0.92 : 1)
			.onHover { isHovered = $0 }
	}
}

private struct AutomationHint: View {
	private static let names = [Players.music: "Music", Players.spotify: "Spotify"]

	let players: Set<String>

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			Text("macOS doesn't let MacTweaks ask \(players.compactMap { Self.names[$0] }.sorted().formatted()) what's playing. The buttons still work.")
				.font(.callout)
				.foregroundStyle(WidgetPalette.secondary)
				.fixedSize(horizontal: false, vertical: true)

			Button("Open Automation settings…") {
				if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") { NSWorkspace.shared.open(url) }
			}
			.buttonStyle(CapsuleStyle())
		}
	}
}
