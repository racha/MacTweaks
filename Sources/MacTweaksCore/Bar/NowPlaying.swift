import Foundation

public struct Song: Equatable {
	/// Where playback was, and when that was read.
	public struct Position: Equatable {
		public let seconds: Double
		public let date: Date

		public init(_ seconds: Double, at date: Date) {
			self.seconds = seconds
			self.date = date
		}
	}

	public let title: String
	public let artist: String
	public private(set) var isPlaying: Bool
	/// In seconds. Nil for radio.
	public private(set) var duration: Double?
	public private(set) var position: Position?
	/// Only from Spotify. Music hands over the picture itself.
	public private(set) var artwork: URL?

	public init(title: String, artist: String, isPlaying: Bool, duration: Double? = nil, position: Position? = nil, artwork: URL? = nil) {
		self.title = title
		self.artist = artist
		self.isPlaying = isPlaying
		self.duration = duration.flatMap { $0 > 0 ? $0 : nil }
		self.position = position
		self.artwork = artwork
	}

	/// What Music and Spotify send when playback changes. Nil when the player stopped. Both give the length in ms, and only Spotify says where it is.
	public init?(notification: [AnyHashable: Any], at date: Date = .now) {
		guard let state = notification["Player State"] as? String, state != "Stopped", let title = notification["Name"] as? String, !title.isEmpty else { return nil }

		func number(_ key: String) -> Double? { (notification[key] as? NSNumber)?.doubleValue }
		self.init(
			title: title, artist: notification["Artist"] as? String ?? "", isPlaying: state == "Playing",
			duration: (number("Total Time") ?? number("Duration")).map { $0 / 1000 }, position: number("Playback Position").map { Position($0, at: date) }
		)
	}

	/// Seconds from the start, worked out from the last read.
	public func seconds(at date: Date) -> Double? {
		position.map { min(max(0, $0.seconds + (isPlaying ? date.timeIntervalSince($0.date) : 0)), duration ?? .infinity) }
	}

	/// From 0 to 1.
	public func progress(at date: Date) -> Double? { seconds(at: date).flatMap { seconds in duration.map { seconds / $0 } } }

	public func isSameTrack(as other: Song) -> Bool { title == other.title && artist == other.artist }

	/// Ahead of the player's own answer.
	public func playing(_ isPlaying: Bool, at date: Date) -> Song {
		var song = self
		song.position = seconds(at: date).map { Position($0, at: date) }
		song.isPlaying = isPlaying
		return song
	}

	public func moved(to seconds: Double, at date: Date) -> Song {
		var song = self
		song.position = Position(seconds, at: date)
		return song
	}

	/// Fills what a notification leaves out with what was known about the same track. A track that was over has started again, at an unknown place.
	public func completed(from old: Song?, at date: Date) -> Song {
		guard let old, isSameTrack(as: old) else { return self }

		var song = self
		song.duration = duration ?? old.duration
		song.artwork = artwork ?? old.artwork
		if position == nil, let seconds = old.seconds(at: date), seconds < old.duration ?? .infinity { song.position = Position(seconds, at: date) }
		return song
	}
}

/// What a player says when a script asks for its song.
public enum PlayerAnswer: Equatable {
	case song(Song)
	case nothing
	/// The user hasn't allowed Automation for this player.
	case refused

	private static let refusedCode = "-1743"

	/// Reads "playing" or "paused", the title, the artist, the length and the position in ms and the artwork's address, or "error" and its number, each on its own line.
	public init(scriptOutput: String, at date: Date = .now) {
		let lines = scriptOutput.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
		guard lines.count > 1, !lines[1].isEmpty else { self = .nothing; return }

		func line(_ index: Int) -> String? { lines.indices.contains(index) && !lines[index].isEmpty ? lines[index] : nil }
		func seconds(_ index: Int) -> Double? { line(index).flatMap(Double.init).map { $0 / 1000 } }
		switch lines[0] {
		case "playing", "paused":
			let position = seconds(4).map { Song.Position($0, at: date) }
			self = .song(Song(title: lines[1], artist: line(2) ?? "", isPlaying: lines[0] == "playing", duration: seconds(3), position: position, artwork: line(5).flatMap(URL.init)))
		case "error" where lines[1] == Self.refusedCode: self = .refused
		default: self = .nothing
		}
	}

	/// The bytes in osascript's text for raw data, «data tdtaFFD8…». Nil for anything else.
	public static func data(scriptOutput: String) -> Data? {
		let prefix = "«data "
		let typeLength = 4
		let text = scriptOutput.trimmingCharacters(in: .whitespacesAndNewlines)
		guard text.hasPrefix(prefix), text.hasSuffix("»") else { return nil }

		let digits = Array(text.dropFirst(prefix.count + typeLength).dropLast().utf8)
		guard !digits.isEmpty, digits.count.isMultiple(of: 2) else { return nil }

		var data = Data(capacity: digits.count / 2)
		for index in stride(from: 0, to: digits.count, by: 2) {
			guard let high = hexValue(digits[index]), let low = hexValue(digits[index + 1]) else { return nil }

			data.append(high << 4 | low)
		}
		return data
	}

	private static func hexValue(_ digit: UInt8) -> UInt8? { Character(UnicodeScalar(digit)).hexDigitValue.map(UInt8.init) }
}

/// The songs of all players. The player that started playing last wins, also after it pauses.
public struct NowPlaying: Equatable {
	private var songs: [String: Song] = [:]
	private var order: [String] = [] // the winner is last

	public init() {}

	public var player: String? { order.last }
	public var song: Song? { player.flatMap { songs[$0] } }

	public func song(of player: String) -> Song? { songs[player] }

	/// `song` is nil when the player stopped or quit.
	public mutating func update(_ player: String, song: Song?) {
		let wasPlaying = songs[player]?.isPlaying == true
		songs[player] = song
		guard let song else { return order.removeAll { $0 == player } }

		if song.isPlaying, !wasPlaying {
			order.removeAll { $0 == player }
			order.append(player)
		} else if !order.contains(player) {
			order.insert(player, at: 0)
		}
	}
}

/// The only thing MacTweaks ever downloads: covers from Spotify's image servers.
public enum CoverDownload {
	public static let maxBytes = 5 * 1024 * 1024
	private static let host = "scdn.co"
	private static let types: Set = ["image/jpeg", "image/png", "image/webp"]

	/// Also asked for every redirect.
	public static func allows(_ url: URL) -> Bool {
		guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil, [nil, 443].contains(url.port) else { return false }
		return url.host()?.lowercased().hasSuffix(".\(host)") == true
	}

	public static func allows(type: String?, length: Int64) -> Bool { type.map { types.contains($0.lowercased()) } == true && length <= Int64(maxBytes) }
}

/// A colour that stands for a cover and can be read on a widget.
public struct CoverColor: Equatable {
	public var red: Double
	public var green: Double
	public var blue: Double

	private static let hueCount = 12
	/// Below this mean colourfulness a cover counts as grey.
	private static let minimumColor = 0.04
	private static let saturation = 0.55...0.9
	private static let lightness = 0.55...0.75
	private static let minimumContrast = 4.5
	private static let background = CoverColor(red: 20 / 255, green: 20 / 255, blue: 22 / 255)

	public init(red: Double, green: Double, blue: Double) {
		self.red = red
		self.green = green
		self.blue = blue
	}

	/// The mean of the strongest hue, because the mean of all of them is brown. `pixels` has 4 bytes each, red first. Nil for a grey cover.
	public init?(pixels: [UInt8]) {
		var sums = Array(repeating: (weight: 0.0, red: 0.0, green: 0.0, blue: 0.0), count: Self.hueCount)
		for index in stride(from: 0, to: pixels.count - 3, by: 4) {
			let color = CoverColor(red: Double(pixels[index]) / 255, green: Double(pixels[index + 1]) / 255, blue: Double(pixels[index + 2]) / 255)
			let weight = color.chroma
			let bin = Int((color.hue * Double(Self.hueCount)).rounded()) % Self.hueCount
			sums[bin].weight += weight
			sums[bin].red += color.red * weight
			sums[bin].green += color.green * weight
			sums[bin].blue += color.blue * weight
		}
		let total = sums.reduce(0) { $0 + $1.weight }
		guard total > Self.minimumColor * Double(pixels.count / 4), let best = sums.max(by: { $0.weight < $1.weight }) else { return nil }

		self = CoverColor(red: best.red / best.weight, green: best.green / best.weight, blue: best.blue / best.weight).readable
	}

	/// WCAG's contrast with a widget's background.
	var contrast: Double { (luminance + 0.05) / (Self.background.luminance + 0.05) }

	private var strongest: Double { max(red, green, blue) }
	private var weakest: Double { min(red, green, blue) }
	private var chroma: Double { strongest - weakest }

	/// From 0 to 1.
	private var hue: Double {
		guard chroma > 0 else { return 0 }

		let sixth = strongest == red ? (green - blue) / chroma : strongest == green ? (blue - red) / chroma + 2 : (red - green) / chroma + 4
		return (sixth / 6 + 1).truncatingRemainder(dividingBy: 1)
	}

	private var luminance: Double {
		func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
		return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
	}

	private var readable: CoverColor {
		var lightness = min(max((strongest + weakest) / 2, Self.lightness.lowerBound), Self.lightness.upperBound)
		let range = 1 - abs(strongest + weakest - 1)
		let saturation = min(max(range > 0 ? chroma / range : 0, Self.saturation.lowerBound), Self.saturation.upperBound)
		var color = CoverColor(hue: hue, saturation: saturation, lightness: lightness)
		while color.contrast < Self.minimumContrast, lightness < 1 {
			lightness += 0.02
			color = CoverColor(hue: hue, saturation: saturation, lightness: lightness)
		}
		return color
	}

	private init(hue: Double, saturation: Double, lightness: Double) {
		func channel(_ offset: Double) -> Double {
			let place = (offset + hue * 12).truncatingRemainder(dividingBy: 12)
			return lightness - saturation * min(lightness, 1 - lightness) * max(-1, min(place - 3, 9 - place, 1))
		}
		self.init(red: channel(0), green: channel(8), blue: channel(4))
	}
}
