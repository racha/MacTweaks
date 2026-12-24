public enum ModifierKind: String, Codable, CaseIterable { case command, option, control, shift, fn }

public enum KeySide: String, Codable { case left, right, either }

public struct ModifierKey: Codable, Hashable {
	public var kind: ModifierKind
	public var side: KeySide // ignored for fn

	public init(kind: ModifierKind, side: KeySide = .either) {
		self.kind = kind
		self.side = side
	}

	func isDown(in rawFlags: UInt64) -> Bool {
		let (left, right, aggregate) = kind.flagBits
		switch side {
		case _ where kind == .fn: return rawFlags & aggregate != 0
		case .left: return rawFlags & left != 0
		case .right: return rawFlags & right != 0
		case .either: return rawFlags & (left | right | aggregate) != 0
		}
	}
}

extension ModifierKind {
	// Side bits are NX_DEVICE*KEYMASK, aggregates are CGEventFlags masks.
	var flagBits: (left: UInt64, right: UInt64, aggregate: UInt64) {
		switch self {
		case .command: (0x8, 0x10, 0x100000)
		case .option: (0x20, 0x40, 0x80000)
		case .control: (0x1, 0x2000, 0x40000)
		case .shift: (0x2, 0x4, 0x20000)
		case .fn: (0, 0, 0x800000)
		}
	}
}

public struct ActivationKey: Codable, Equatable {
	public static let defaultKeys = [ModifierKey(kind: .command, side: .right)]

	public var keys: [ModifierKey]

	public init(keys: [ModifierKey] = defaultKeys) {
		self.keys = keys.isEmpty ? Self.defaultKeys : keys
	}

	public init(from decoder: Decoder) throws {
		self.init(keys: try decoder.container(keyedBy: CodingKeys.self).decode([ModifierKey].self, forKey: .keys))
	}

	public func matches(rawFlags: UInt64) -> Bool {
		// An empty list would otherwise count as always held.
		!keys.isEmpty && keys.allSatisfy { $0.isDown(in: rawFlags) }
	}
}
