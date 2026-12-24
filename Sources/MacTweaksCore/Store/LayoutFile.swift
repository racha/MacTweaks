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
		for index in layout.shapes.indices { layout.shapes[index].id = UUID() }
		return layout
	}
}
