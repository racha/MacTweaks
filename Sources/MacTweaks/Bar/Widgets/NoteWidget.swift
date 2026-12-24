import MacTweaksCore
import Observation
import SwiftUI

@MainActor
final class NoteWidget: BarWidget {
	let kind = WidgetKind.note
	let clickOpensCard = true
	let cardTakesKeyboard = true
	var value: String { note.firstLine ?? "Empty note" }
	var tile: AnyView { AnyView(NoteTile(note: note)) }
	var card: AnyView { AnyView(NoteCard(note: note)) }

	private let note: Note

	init(folder: URL) { note = Note(store: NoteStore(folder: folder)) }

	func stop() { note.saveNow() }
}

@MainActor
@Observable
private final class Note {
	private static let saveDelay = Duration.seconds(0.5)

	var text = "" { didSet { if text != oldValue { scheduleSave() } } }
	private(set) var error: String?
	/// An unreadable note can't be edited, because saving would replace it.
	private(set) var isReadable = true

	@ObservationIgnored private let store: NoteStore
	@ObservationIgnored private var hasUnsavedChanges = false
	@ObservationIgnored private var pendingSave: Task<Void, Never>?

	init(store: NoteStore) {
		self.store = store
		do {
			_text = try store.load()
		} catch {
			isReadable = false
			self.error = "Your note couldn't be read: \(error.localizedDescription)"
		}
	}

	var firstLine: String? { text.split(whereSeparator: \.isNewline).lazy.map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } }

	func saveNow() {
		pendingSave?.cancel()
		guard hasUnsavedChanges else { return }

		do {
			try store.save(text)
			hasUnsavedChanges = false
			error = nil
		} catch {
			self.error = "Your note isn't saved: \(error.localizedDescription)"
		}
	}

	private func scheduleSave() {
		hasUnsavedChanges = true
		pendingSave?.cancel()
		pendingSave = Task { [weak self] in
			do { try await Task.sleep(for: Self.saveDelay) } catch { return }
			self?.saveNow()
		}
	}
}

private struct NoteTile: View {
	let note: Note

	@Environment(\.tileSize) private var size

	var body: some View {
		if let firstLine = note.firstLine {
			Text(firstLine)
				.font(Look.detail(size))
				.foregroundStyle(.white)
				.lineLimit(3)
				.multilineTextAlignment(.leading)
				.padding(size.height * 0.12)
				.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
		} else {
			Image(systemName: WidgetKind.note.symbol).font(.system(size: size.height * 0.52, weight: .medium)).foregroundStyle(Look.yellow).frame(maxWidth: .infinity, maxHeight: .infinity)
		}
	}
}

private struct NoteCard: View {
	@Bindable var note: Note
	@FocusState private var isFocused: Bool

	var body: some View {
		LookCard(kind: .note, tint: Look.yellow, width: 300) {
			TextEditor(text: $note.text)
				.font(.body)
				.scrollContentBackground(.hidden)
				.focused($isFocused)
				.disabled(!note.isReadable)
				.frame(height: 180)
				.overlay(alignment: .topLeading) {
					// Starts where the editor's own text does.
					if note.text.isEmpty, note.isReadable { Text("Empty note").foregroundStyle(Look.secondary).padding(.leading, 5).allowsHitTesting(false).accessibilityHidden(true) }
				}
				.padding(10)
				.background(Look.cardControl, in: .rect(cornerRadius: 12))
				.accessibilityLabel("Note")

			if let error = note.error {
				HStack(alignment: .firstTextBaseline) {
					LookNote(text: error, color: Look.red)

					if note.isReadable {
						Spacer()

						Button("Try again") { note.saveNow() }.buttonStyle(LookCapsuleStyle(tint: Look.yellow))
					}
				}
			}
		}
		.onAppear { isFocused = true }
		.onDisappear { note.saveNow() }
	}
}
