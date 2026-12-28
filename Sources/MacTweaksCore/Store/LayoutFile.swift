import CoreGraphics
import Foundation

public enum LayoutFileError: LocalizedError, Equatable {
	case notJSON, wrongFormat, newerVersion(Int), damaged

	public var errorDescription: String? {
		switch self {
		case .notJSON: "This file can't be read. It isn't valid JSON."
		case .wrongFormat: "This file isn't a Pad layout."
		case .newerVersion(let version): "This layout was made by a newer version of MacTweaks (file version \(version)). Update MacTweaks to open it."
		case .damaged: "This Pad layout is damaged or incomplete."
		}
	}
}

public enum LayoutFile {
	private struct Envelope: Codable {
		var format = LayoutFile.format
		var version = LayoutFile.version
		var layout: Layout
	}

	/// From the app's earlier name. It stays, so files exported by either version open in both.
	private static let format = "holdpad-layout"
	private static let version = 1
	/// Far more than anyone teaches by hand. A file from someone else with more would only slow down every stroke.
	private static let (maxShapes, maxSamples, maxPoints) = (50, 10, 1000)
	private static let longestText = 80

	public static func encode(_ layout: Layout) throws -> Data {
		let encoder = JSONEncoder()
		encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
		return try encoder.encode(Envelope(layout: layout))
	}

	public static func decode(_ data: Data) throws -> Layout {
		guard let json = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) else { throw LayoutFileError.notJSON }
		guard let file = json as? [String: Any], file["format"] as? String == format else { throw LayoutFileError.wrongFormat }
		guard let fileVersion = file["version"] as? Int else { throw LayoutFileError.damaged }
		guard fileVersion <= version else { throw LayoutFileError.newerVersion(fileVersion) }
		guard var layout = try? JSONDecoder().decode(Envelope.self, from: data).layout else { throw LayoutFileError.damaged }

		layout.id = UUID()
		for index in layout.buttons.indices { layout.buttons[index].id = UUID() }
		layout.shapes = layout.shapes.prefix(maxShapes).map { shape in
			var shape = shape
			shape.id = UUID()
			shape.samples = shape.samples.prefix(maxSamples).map(thinned)
			return shape
		}
		return layout
	}

	/// Evenly spread points keep the stroke's form.
	private static func thinned(_ points: [CGPoint]) -> [CGPoint] {
		guard points.count > maxPoints else { return points }
		return (0..<maxPoints).map { points[$0 * (points.count - 1) / (maxPoints - 1)] }
	}

	/// What a layout does beyond pressing keys, in plain words: one line for each action that opens a file, a folder or an address, types text or runs a Shortcut.
	/// A layout from someone else is shown these before it is added, because the names on its buttons are free text.
	public static func farReaching(in layout: Layout) -> [String] {
		func lines(_ place: String, _ actions: [PadAction]) -> [String] { actions.compactMap(reach).map { "\(place): \($0)" } }
		func edge(_ name: String, _ slider: SliderAction?) -> [String] {
			guard case .custom(let up, let down) = slider else { return [] }
			return lines("\(name) edge", [up, down])
		}

		let buttons = layout.buttons.flatMap { lines("Button \(short($0.title))", [$0.action]) }
		let shapes = layout.shapes.flatMap { lines("Shape \(short($0.name))", [$0.action]) }
		return buttons + edge("Left", layout.left) + edge("Right", layout.right) + edge("Bottom", layout.bottom) + shapes
	}

	private static func reach(of action: PadAction) -> String? {
		switch action {
		case .openFile(let path): "opens the file \(short(path))"
		case .openFolder(let path): "opens the folder \(short(path))"
		case .openLink(let url): "opens \(short(url))"
		case .typeText(let text): "types “\(short(text))”"
		case .runShortcut(let name): "runs the Shortcut “\(short(name))”"
		default: nil
		}
	}

	private static func short(_ text: String) -> String {
		let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
		return line.count > longestText ? line.prefix(longestText) + "…" : line
	}
}
