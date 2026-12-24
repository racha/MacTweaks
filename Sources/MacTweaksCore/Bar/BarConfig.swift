public enum WidgetKind: String, Codable, CaseIterable {
	case nowPlaying, timer, battery, upNext, activity, sound, keepAwake, clipboard, calculator, note

	/// How many blank Dock tiles the widget covers.
	public var tiles: Int {
		switch self {
		case .nowPlaying: 4
		case .timer: 3
		case .upNext, .activity: 2
		case .battery, .sound, .keepAwake, .clipboard, .calculator, .note: 1
		}
	}

	/// Works on while the Dock is hidden. The others only run while the Dock or their card is visible.
	public var runsHidden: Bool { [.timer, .keepAwake, .clipboard].contains(self) }
}

public struct BarConfig: Codable, Equatable {
	public static let maxTiles = 12

	public var enabled: Bool
	/// Never repeats a widget and never needs more than `maxTiles`. What doesn't fit is dropped.
	public var widgets: [WidgetKind] { didSet { widgets = Self.fitting(widgets) } }

	public var usedTiles: Int { Self.tiles(widgets) }

	public init(enabled: Bool = false, widgets: [WidgetKind] = [.nowPlaying, .timer, .battery, .activity]) {
		self.enabled = enabled
		self.widgets = Self.fitting(widgets)
	}

	/// Keeps what it can read, because a widget this build doesn't know must not cost the others.
	public init(from decoder: Decoder) throws {
		let values = try decoder.container(keyedBy: CodingKeys.self)
		let enabled = (try? values.decode(Bool.self, forKey: .enabled)) ?? false
		guard let names = try? values.decode([String].self, forKey: .widgets) else {
			self.init(enabled: enabled)
			return
		}

		self.init(enabled: enabled, widgets: names.compactMap(WidgetKind.init))
	}

	public func hasRoom(for kind: WidgetKind) -> Bool { usedTiles + kind.tiles <= Self.maxTiles }

	private static func tiles(_ widgets: [WidgetKind]) -> Int { widgets.reduce(0) { $0 + $1.tiles } }

	private static func fitting(_ widgets: [WidgetKind]) -> [WidgetKind] {
		widgets.reduce(into: []) { kept, kind in
			if !kept.contains(kind), tiles(kept) + kind.tiles <= maxTiles { kept.append(kind) }
		}
	}
}
