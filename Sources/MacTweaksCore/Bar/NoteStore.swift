import Foundation

public struct NoteStore {
	private let url: URL

	public init(folder: URL) { url = folder.appending(path: "note.txt") }

	/// Empty when there is no note yet.
	public func load() throws -> String {
		do {
			return try String(contentsOf: url, encoding: .utf8)
		} catch CocoaError.fileReadNoSuchFile {
			return ""
		}
	}

	public func save(_ text: String) throws {
		try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
		try Data(text.utf8).write(to: url, options: .atomic)
	}
}
