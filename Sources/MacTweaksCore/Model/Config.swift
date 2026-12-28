public enum IndicatorMode: String, Codable { case indicator, wholePad, none }

public enum IndicatorPlacement: String, Codable { case bottomOfScreen, besidePointer }

public enum AppStyle: String, Codable, CaseIterable { case flat, transparent }

public struct Config: Codable, Equatable {
	public static let currentVersion = 1
	public static let hapticRange = -2...2

	public var version: Int
	public var enabled: Bool
	public var activationKey: ActivationKey
	public var indicatorMode: IndicatorMode
	public var indicatorPlacement: IndicatorPlacement
	public var haptics: Bool
	public var hapticStrength: Int // in `hapticRange`, higher is stronger
	public var hapticSpacing: Int // in `hapticRange`, higher is more often
	public var volumeSound: Bool
	public var style: AppStyle
	public var bar: BarConfig
	public var layouts: [Layout] // layouts[0] = Everything, always present

	public init(
		version: Int = currentVersion, enabled: Bool = true, activationKey: ActivationKey = ActivationKey(),
		indicatorMode: IndicatorMode = .indicator, indicatorPlacement: IndicatorPlacement = .bottomOfScreen,
		haptics: Bool = true, hapticStrength: Int = 0, hapticSpacing: Int = 0, volumeSound: Bool = false,
		style: AppStyle = .transparent, bar: BarConfig = BarConfig(), layouts: [Layout] = [.everything]
	) {
		self.version = version
		self.enabled = enabled
		self.activationKey = activationKey
		self.indicatorMode = indicatorMode
		self.indicatorPlacement = indicatorPlacement
		self.haptics = haptics
		self.hapticStrength = Self.clamped(hapticStrength)
		self.hapticSpacing = Self.clamped(hapticSpacing)
		self.volumeSound = volumeSound
		self.style = style
		self.bar = bar
		self.layouts = Self.everythingFirst(layouts)
	}

	public init(from decoder: Decoder) throws {
		let values = try decoder.container(keyedBy: CodingKeys.self)
		let version = try values.decode(Int.self, forKey: .version)
		guard version <= Self.currentVersion else {
			throw DecodingError.dataCorruptedError(forKey: .version, in: values, debugDescription: "Made by a newer MacTweaks (version \(version)).")
		}

		self.init(
			version: version,
			enabled: try values.decode(Bool.self, forKey: .enabled),
			activationKey: try values.decode(ActivationKey.self, forKey: .activationKey),
			indicatorMode: try values.decode(IndicatorMode.self, forKey: .indicatorMode),
			indicatorPlacement: try values.decode(IndicatorPlacement.self, forKey: .indicatorPlacement),
			haptics: try values.decode(Bool.self, forKey: .haptics),
			// These five are newer than version 1 itself. A file without them, or with values this build doesn't know, has to keep everything else.
			hapticStrength: (try? values.decode(Int.self, forKey: .hapticStrength)) ?? 0,
			hapticSpacing: (try? values.decode(Int.self, forKey: .hapticSpacing)) ?? 0,
			volumeSound: (try? values.decode(Bool.self, forKey: .volumeSound)) ?? false,
			style: (try? values.decode(AppStyle.self, forKey: .style)) ?? .transparent,
			bar: (try? values.decode(BarConfig.self, forKey: .bar)) ?? BarConfig(),
			layouts: try values.decode([Layout].self, forKey: .layouts)
		)
	}

	/// Whether these modifier flags hold the pad. Without a trackpad the key stays a plain key, or holding it would stop a mouse for nothing.
	public func holdsPad(rawFlags: UInt64, hasTrackpad: Bool) -> Bool { enabled && hasTrackpad && activationKey.matches(rawFlags: rawFlags) }

	public func layout(forFrontApp bundleID: String?) -> Layout {
		guard let bundleID else { return layouts[0] }
		if let exact = layouts.first(where: { $0.bundleID == bundleID }) { return exact }

		let prefixed = layouts.filter { layout in layout.bundleID.map { bundleID.hasPrefix($0 + ".") } ?? false }
		return prefixed.max { ($0.bundleID?.count ?? 0) < ($1.bundleID?.count ?? 0) } ?? layouts[0]
	}

	private static func clamped(_ setting: Int) -> Int { min(max(setting, hapticRange.lowerBound), hapticRange.upperBound) }

	private static func everythingFirst(_ layouts: [Layout]) -> [Layout] {
		[layouts.first { $0.bundleID == nil } ?? .everything] + layouts.filter { $0.bundleID != nil }
	}
}
