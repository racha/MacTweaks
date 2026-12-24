import Foundation

public struct PadTemplate: Identifiable {
	public var id: String
	public var name: String
	public var isApp: Bool
	public var layout: Layout

	public init(id: String, name: String, isApp: Bool, layout: Layout) {
		self.id = id
		self.name = name
		self.isApp = isApp
		self.layout = layout
	}
}

public enum Templates { public static let all = apps + everyday }

/// ANSI virtual key codes, the same numbers as `kVK_*` in Carbon.
enum Key: UInt16 {
	case a = 0, s = 1, d = 2, f = 3, h = 4, g = 5, z = 6, x = 7, c = 8, v = 9, b = 11, q = 12, w = 13, e = 14, r = 15, y = 16, t = 17
	case one = 18, two = 19, three = 20, four = 21, equal = 24, seven = 26, minus = 27, eight = 28, zero = 29
	case rightBracket = 30, o = 31, u = 32, leftBracket = 33, i = 34, p = 35, returnKey = 36, l = 37, j = 38, quote = 39, k = 40
	case semicolon = 41, backslash = 42, comma = 43, slash = 44, n = 45, m = 46, period = 47, space = 49, grave = 50, delete = 51
	case f9 = 101, pageUp = 116, forwardDelete = 117, pageDown = 121, left = 123, right = 124, down = 125, up = 126
}

/// Short forms that keep the template tables readable.
extension Templates {
	static func press(_ key: Key, _ modifiers: ModifierKind...) -> PadAction { .shortcut(KeyCombo(keyCode: key.rawValue, modifiers: modifiers)) }

	static func button(_ title: String, _ symbol: String, _ action: PadAction, weight: Double = 1) -> PadButton {
		PadButton(title: title, symbol: symbol, action: action, weight: weight)
	}

	/// A built-in shape with its own action.
	static func shape(_ name: String, _ action: PadAction) -> Shape {
		guard let samples = BuiltInShapes.all.first(where: { $0.name == name })?.samples else { preconditionFailure("No built-in shape named \(name)") }

		return Shape(name: name, action: action, samples: samples)
	}

	static func app(
		_ name: String, _ bundleID: String, _ buttons: [PadButton],
		left: SliderAction? = nil, right: SliderAction? = nil, bottom: SliderAction? = nil, shapes: [Shape] = []
	) -> PadTemplate {
		let layout = Layout(name: name, bundleID: bundleID, buttons: buttons, left: left, right: right, bottom: bottom, shapes: shapes)
		return PadTemplate(id: "app." + slug(name), name: name, isApp: true, layout: layout)
	}

	static func general(
		_ name: String, _ buttons: [PadButton],
		left: SliderAction? = nil, right: SliderAction? = nil, bottom: SliderAction? = nil, drawEnabled: Bool = true, shapes: [Shape] = []
	) -> PadTemplate {
		let layout = Layout(name: name, buttons: buttons, left: left, right: right, bottom: bottom, drawEnabled: drawEnabled, shapes: shapes)
		return PadTemplate(id: "everyday." + slug(name), name: name, isApp: false, layout: layout)
	}

	private static func slug(_ name: String) -> String { name.lowercased().replacingOccurrences(of: " ", with: "-") }
}
