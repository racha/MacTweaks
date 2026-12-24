import Foundation

public struct ConfigStore {
	public enum LoadIssue: Equatable {
		case movedAside(to: URL)
		case couldNotMoveAside
		case couldNotCopyOldSettings
	}

	/// Everything MacTweaks saves goes here.
	public var folder: URL { url.deletingLastPathComponent() }

	private let url: URL
	private let oldURL: URL?

	/// The first load copies `oldURL`, the settings file of the app's earlier name, when there is none at `url` yet.
	public init(url: URL, oldURL: URL? = nil) {
		self.url = url
		self.oldURL = oldURL
	}

	public func load() -> Config { loadReportingIssue().config }

	/// `issue` is set when saved settings could not be used and the defaults were used instead.
	public func loadReportingIssue() -> (config: Config, issue: LoadIssue?) {
		do { try copyOldSettings() } catch { return (Config(), .couldNotCopyOldSettings) }

		do {
			return (try read() ?? Config(), nil)
		} catch {
			guard let backup = try? moveAside() else { return (Config(), .couldNotMoveAside) }
			return (Config(), .movedAside(to: backup))
		}
	}

	public func save(_ config: Config) throws {
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		// Checked on every save, so an unreadable file that load could not move is still never overwritten.
		do { _ = try read() } catch { _ = try moveAside() }

		let encoder = JSONEncoder()
		encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
		try encoder.encode(config).write(to: url, options: .atomic)
	}

	/// Only reads the old file. A file moved aside counts as settings too, or an unreadable old file would be copied again on every launch.
	private func copyOldSettings() throws {
		let prefix = url.deletingPathExtension().lastPathComponent + "."
		let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
		guard let oldURL, !files.contains(where: { $0.hasPrefix(prefix) }) else { return }

		do {
			let old = try Data(contentsOf: oldURL)
			try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
			try old.write(to: url, options: .atomic)
		} catch CocoaError.fileReadNoSuchFile {}
	}

	/// Nil when there is no file yet.
	private func read() throws -> Config? {
		do {
			return try JSONDecoder().decode(Config.self, from: Data(contentsOf: url))
		} catch CocoaError.fileReadNoSuchFile {
			return nil
		}
	}

	private func moveAside() throws -> URL {
		let milliseconds = Int(Date().timeIntervalSince1970 * 1000)
		let name = "\(url.deletingPathExtension().lastPathComponent).corrupt-\(milliseconds).json"
		let backup = folder.appendingPathComponent(name)
		try FileManager.default.moveItem(at: url, to: backup)
		return backup
	}
}
