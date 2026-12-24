import AppKit
import MacTweaksCore
import Observation
import SwiftUI

@MainActor
final class ClipboardWidget: BarWidget {
	let kind = WidgetKind.clipboard
	let clickOpensCard = true
	var value: String {
		let count = clipboard.history.texts.count
		return count == 0 ? "No texts" : count == 1 ? "1 text" : "\(count) texts"
	}
	var tile: AnyView { AnyView(ClipboardTile(clipboard: clipboard)) }
	var card: AnyView { AnyView(ClipboardCard(clipboard: clipboard)) }

	private let clipboard = Clipboard()

	init(folder: URL) {}

	func start() { clipboard.start() }
	func stop() { clipboard.stop() }
}

private enum ClipboardProblem {
	case blocked, asksEachTime

	var text: String {
		switch self {
		case .blocked: "macOS doesn't let MacTweaks read the clipboard, so new texts aren't collected. Allow it in Privacy settings, then open this card again."
		case .asksEachTime: "macOS asks each time MacTweaks reads the clipboard, so new texts are only collected when you open this card. Allow it in Privacy settings to collect them as you copy."
		}
	}
}

@MainActor
@Observable
private final class Clipboard {
	private static let noticeTime = Duration.seconds(1.5)

	private(set) var history = ClipboardHistory()
	private(set) var problem: ClipboardProblem?
	private(set) var notice: String?

	@ObservationIgnored private var reader: ClipboardReader?
	@ObservationIgnored private var pendingNotice: Task<Void, Never>?

	func start() {
		guard reader == nil else { return }

		reader = ClipboardReader { [weak self] text, problem in
			guard let self else { return }
			if let text { history.add(text) }
			if self.problem != problem { self.problem = problem }
		}
	}

	func stop() {
		reader?.stop()
		reader = nil
		pendingNotice?.cancel()
		history.clear()
		problem = nil
		notice = nil
	}

	func cardOpened() { reader?.checkAgain() }
	func remove(_ text: String) { history.remove(text) }
	func clear() { history.clear() }

	func copy(_ text: String) {
		reader?.copy(text) { [weak self] succeeded in
			guard let self else { return }
			if succeeded, history.texts.contains(text) { history.add(text) }
			show(notice: succeeded ? "Copied" : "Couldn't copy")
		}
	}

	private func show(notice: String) {
		self.notice = notice
		AccessibilityNotification.Announcement(notice).post()
		pendingNotice?.cancel()
		pendingNotice = Task { [weak self] in
			do { try await Task.sleep(for: Self.noticeTime) } catch { return }
			self?.notice = nil
		}
	}
}

/// Uses the clipboard on its own queue only, because a read waits for the app that copied and for macOS's question.
private final class ClipboardReader: @unchecked Sendable {
	private static let interval = 1.0
	/// Apps clear the clipboard first, then add the text and the mark that hides it.
	private static let settleTime = 0.1

	private let pasteboard = NSPasteboard.general
	private let queue = DispatchQueue(label: "app.mactweaks.clipboard", qos: .utility)
	private let timer: DispatchSourceTimer
	private let report: @MainActor (String?, ClipboardProblem?) -> Void
	private var lastCount: Int
	private var isRefused = false

	init(report: @escaping @MainActor (String?, ClipboardProblem?) -> Void) {
		self.report = report
		lastCount = pasteboard.changeCount
		timer = DispatchSource.makeTimerSource(queue: queue)
		timer.setEventHandler { [weak self] in self?.check() }
		timer.schedule(deadline: .now() + Self.interval, repeating: Self.interval, leeway: .milliseconds(200))
		timer.activate()
	}

	/// Nothing is reported after this, even when a read is still waiting.
	func stop() { timer.cancel() }

	func checkAgain() { queue.async { self.check(cardOpened: true) } }

	func copy(_ text: String, done: @escaping @MainActor (Bool) -> Void) {
		queue.async { [self] in
			guard !timer.isCancelled else { return }

			lastCount = pasteboard.clearContents()
			let succeeded = pasteboard.setString(text, forType: .string)
			onMain { done(succeeded) }
		}
	}

	private func check(cardOpened: Bool = false) {
		if cardOpened { isRefused = false }
		let count = pasteboard.changeCount
		guard !timer.isCancelled, !isRefused, cardOpened || count != lastCount else { return }

		let problem = accessProblem
		guard count != lastCount, problem == nil || (problem == .asksEachTime && cardOpened) else { return send(nil, problem) }

		Thread.sleep(forTimeInterval: Self.settleTime)
		let types = pasteboard.types ?? []
		guard !timer.isCancelled else { return }
		guard types.contains(.string), ClipboardHistory.allows(types: types.map(\.rawValue)) else {
			lastCount = count
			return send(nil, problem)
		}
		guard let text = pasteboard.string(forType: .string) else {
			isRefused = true
			return send(nil, .blocked)
		}
		// Something newer replaced it, so its types weren't the ones checked. The next check reads it.
		guard pasteboard.changeCount == count else { return }

		lastCount = count
		// The first question changes the setting from "default" to "ask".
		send(text, accessProblem)
	}

	private var accessProblem: ClipboardProblem? {
		guard #available(macOS 15.4, *) else { return nil }

		return switch pasteboard.accessBehavior {
		case .alwaysDeny: .blocked
		case .ask: .asksEachTime
		default: nil
		}
	}

	private func send(_ text: String?, _ problem: ClipboardProblem?) { onMain { self.report(text, problem) } }

	private func onMain(_ work: @escaping @MainActor () -> Void) {
		DispatchQueue.main.async { if !self.timer.isCancelled { MainActor.assumeIsolated(work) } }
	}
}

private struct ClipboardTile: View {
	let clipboard: Clipboard

	@Environment(\.tileSize) private var size

	var body: some View {
		let count = clipboard.history.texts.count
		Image(systemName: WidgetKind.clipboard.symbol)
			.font(.system(size: size.height * 0.48, weight: .medium))
			.foregroundStyle(.white)
			.overlay(alignment: .topTrailing) {
				if count > 0 {
					let height = max(14, size.height * 0.34)
					Text("\(count)")
						.font(Look.font(0.21, of: size))
						.foregroundStyle(.white)
						.monospacedDigit()
						.fixedSize()
						.padding(.horizontal, height * 0.24)
						.frame(minWidth: height, minHeight: height)
						.background(Look.blue, in: .capsule)
						.offset(x: height * 0.55, y: -height * 0.3)
				}
			}
			.frame(maxWidth: .infinity, maxHeight: .infinity)
	}
}

private struct ClipboardCard: View {
	private static let listHeight = 260.0

	let clipboard: Clipboard

	var body: some View {
		let texts = clipboard.history.texts
		LookCard(kind: .clipboard, tint: Look.blue, width: 300) {
			if let problem = clipboard.problem {
				VStack(alignment: .leading, spacing: 8) {
					LookNote(text: problem.text, color: .white)
					Button("Open Privacy settings", action: openPrivacySettings).buttonStyle(LookCapsuleStyle(tint: Look.blue, isWide: true))
				}
			}

			if texts.isEmpty {
				if clipboard.problem == nil { LookNote(text: "Texts you copy from now on appear here.") }
			} else {
				ScrollView {
					VStack(spacing: 6) {
						ForEach(texts, id: \.self) { text in ClipboardRow(text: text, copy: { clipboard.copy(text) }, remove: { clipboard.remove(text) }) }
					}
				}
				.clipShape(.rect(cornerRadius: 10))
				.frame(maxHeight: Self.listHeight)
				.fixedSize(horizontal: false, vertical: true)

				HStack {
					LookNote(text: clipboard.notice ?? "Click a text to copy it.")

					Spacer()

					Button("Clear") { clipboard.clear() }.buttonStyle(LookCapsuleStyle())
				}
			}

			Text("Kept only until MacTweaks quits. Hidden items from password managers are skipped, but apps that don't mark them can't be recognised.")
				.font(.caption)
				.foregroundStyle(Look.secondary)
				.fixedSize(horizontal: false, vertical: true)
		}
		.onAppear { clipboard.cardOpened() }
	}

	private func openPrivacySettings() {
		guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard") else { return }

		NSWorkspace.shared.open(url)
	}
}

private struct ClipboardRow: View {
	/// More than two lines of the card can hold.
	private static let previewLength = 200

	let text: String
	let copy: () -> Void
	let remove: () -> Void

	var body: some View {
		HStack(spacing: 8) {
			Button(action: copy) {
				Text(text.drop(while: \.isWhitespace).prefix(Self.previewLength))
					.lineLimit(2)
					.multilineTextAlignment(.leading)
					.frame(maxWidth: .infinity, alignment: .leading)
					.padding(.vertical, 6)
					.contentShape(.rect)
			}
			.buttonStyle(.plain)
			.help("Copy")

			Button("Remove", systemImage: "xmark", action: remove)
				.labelStyle(.iconOnly)
				.buttonStyle(.borderless)
				.foregroundStyle(Look.secondary)
				.help("Remove")
		}
		.padding(.horizontal, 10)
		.background(Look.cardControl, in: .rect(cornerRadius: 10))
	}
}
