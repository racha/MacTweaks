import AppKit
import EventKit
import MacTweaksCore
import Observation
import SwiftUI

@MainActor
final class UpNextWidget: BarWidget {
	let kind = WidgetKind.upNext
	/// Refused access can only be explained in the card.
	var clickOpensCard: Bool { agenda.access == .refused }
	var value: String { agenda.summary }
	var tile: AnyView { AnyView(UpNextTile(agenda: agenda)) }
	var card: AnyView { AnyView(UpNextCard(agenda: agenda, openCalendar: openCalendar)) }

	private let agenda = Agenda()

	init(folder: URL) {}

	func start() { agenda.start() }

	func stop() { agenda.stop() }

	func click() { agenda.access == .allowed ? openCalendar() : agenda.askForAccess() }

	private func openCalendar() {
		guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") else { return }
		NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
	}
}

private enum CalendarAccess {
	case notAsked, allowed, refused

	/// Reading this never asks.
	static var current: CalendarAccess {
		switch EKEventStore.authorizationStatus(for: .event) {
		case .fullAccess: .allowed
		case .denied, .restricted: .refused
		default: .notAsked
		}
	}
}

private struct AgendaItem {
	var event: DayEvent
	var color: Color
}

/// Keeps the slow calendar reads off the main thread.
private actor CalendarReader {
	private let store = EKEventStore()

	func askForAccess() async throws { _ = try await store.requestFullAccessToEvents() }

	func items(on day: Date) -> [AgendaItem] {
		guard let today = Calendar.current.dateInterval(of: .day, for: day) else { return [] }

		return store.events(matching: store.predicateForEvents(withStart: today.start, end: today.end, calendars: nil))
			.filter { event in event.status != .canceled && event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } != true }
			.map { event in
				let title = event.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
				let color = event.calendar.map { Color(nsColor: $0.color) } ?? .secondary
				return AgendaItem(event: DayEvent(title: title.isEmpty ? "Untitled" : title, start: event.startDate, end: event.endDate, isAllDay: event.isAllDay), color: color)
			}
			// Events that end or start right at midnight belong to the other day.
			.filter { $0.event.start < today.end && ($0.event.end > today.start || $0.event.start == today.start) }
			.sorted { ($0.event.isAllDay ? 0 : 1, $0.event.start) < ($1.event.isAllDay ? 0 : 1, $1.event.start) }
	}
}

@MainActor
@Observable
private final class Agenda {
	private(set) var access = CalendarAccess.current
	/// Nil until the calendar was read.
	private(set) var items: [AgendaItem]?
	private(set) var now = Date()
	private(set) var error: String?

	/// A store made before access was given stays empty, so it goes when access changes.
	@ObservationIgnored private var reader: CalendarReader?
	@ObservationIgnored private var tasks: [Task<Void, Never>] = []
	@ObservationIgnored private var isAsking = false

	var next: AgendaItem? {
		guard let items, let event = DayEvent.next(in: items.map(\.event), at: now) else { return nil }
		return items.first { $0.event == event }
	}

	var summary: String {
		switch access {
		case .notAsked: "Allow calendar"
		case .refused: "Calendar not allowed"
		case .allowed: next.map { "\($0.event.title), \($0.event.timeText(at: now))" } ?? (items == nil ? "Loading" : "No more events")
		}
	}

	func start() {
		guard tasks.isEmpty else { return }

		tasks = [
			Task { [weak self] in
				while !Task.isCancelled {
					await self?.refresh()
					// Right after the clock's next minute, so "in 12 min" changes with it.
					try? await Task.sleep(for: .seconds(60 - Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 60)))
				}
			},
			Task { [weak self] in
				for await _ in NotificationCenter.default.notifications(named: .EKEventStoreChanged).map({ _ in }) { await self?.refresh() }
			},
		]
	}

	func stop() {
		tasks.forEach { $0.cancel() }
		tasks = []
	}

	func askForAccess() {
		guard !isAsking else { return }

		isAsking = true
		Task {
			do {
				error = nil
				try await CalendarReader().askForAccess()
			} catch {
				self.error = "Calendar access failed: \(error.localizedDescription)"
			}
			isAsking = false
			access = .current
			guard !tasks.isEmpty else { return }

			stop()
			start()
		}
	}

	private func refresh() async {
		let current = CalendarAccess.current
		if current != access || current != .allowed { (reader, items) = (nil, nil) }
		access = current
		now = Date()
		guard access == .allowed else { return }

		let reader = reader ?? CalendarReader()
		self.reader = reader
		let items = await reader.items(on: now)
		if !Task.isCancelled { self.items = items }
	}
}

private struct UpNextTile: View {
	let agenda: Agenda

	@Environment(\.tileSize) private var size

	var body: some View {
		if agenda.access != .allowed {
			HStack(spacing: size.height * 0.12) {
				Image(systemName: WidgetKind.upNext.symbol).font(.system(size: size.height * 0.42, weight: .medium)).foregroundStyle(Look.red)

				Text(agenda.summary).font(Look.detail(size)).foregroundStyle(.white).lineLimit(2)
			}
			.padding(.horizontal, size.height * 0.14)
			.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
		} else if let next = agenda.next {
			HStack(spacing: size.height * 0.12) {
				Capsule().fill(next.color).frame(width: size.height * 0.08, height: size.height * 0.62)

				VStack(alignment: .leading, spacing: 0) {
					Text(next.event.title).font(Look.title(size)).foregroundStyle(.white)
					Text(next.event.timeText(at: agenda.now)).font(Look.detail(size)).foregroundStyle(Look.secondary).monospacedDigit()
				}
				.lineLimit(1)
			}
			.padding(.horizontal, size.height * 0.16)
			.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
		} else {
			HStack(alignment: .firstTextBaseline, spacing: size.height * 0.1) {
				Text(agenda.now.formatted(.dateTime.day())).font(Look.font(0.72, of: size)).foregroundStyle(.white)
				Text(agenda.now.formatted(.dateTime.weekday(.abbreviated))).font(Look.font(0.34, of: size, .semibold)).foregroundStyle(Look.red)
			}
			.lineLimit(1)
			.fixedSize()
			.frame(maxWidth: .infinity, maxHeight: .infinity)
		}
	}
}

private struct UpNextCard: View {
	private static let listHeight = 260.0

	let agenda: Agenda
	let openCalendar: () -> Void

	var body: some View {
		let color = agenda.next?.color ?? Look.red
		LookCard(kind: .upNext, tint: color) {
			switch agenda.access {
			case .notAsked:
				LookNote(text: "MacTweaks needs your calendar to show today's events here. They stay on this Mac.")

				if let error = agenda.error { LookNote(text: error, color: Look.red) }

				Button("Allow calendar…") { agenda.askForAccess() }.buttonStyle(LookCapsuleStyle(tint: Look.blue, isWide: true))
			case .refused:
				LookNote(text: "MacTweaks isn't allowed to read your calendar. Turn on full access for it in Privacy & Security, under Calendars.")

				Button("Open Calendars settings", action: openPrivacySettings).buttonStyle(LookCapsuleStyle(tint: Look.blue, isWide: true))
			case .allowed:
				if let items = agenda.items, !items.isEmpty {
					ViewThatFits(in: .vertical) {
						list(items)

						ScrollView { list(items) }
					}
					.frame(maxHeight: Self.listHeight)
					.fixedSize(horizontal: false, vertical: true)
				} else {
					LookNote(text: agenda.items == nil ? "Reading your calendar…" : "No events today.")
				}

				Button("Open Calendar", action: openCalendar).buttonStyle(LookCapsuleStyle(isWide: true))
			}
		}
	}

	private func list(_ items: [AgendaItem]) -> some View {
		VStack(alignment: .leading, spacing: 8) {
			ForEach(Array(items.enumerated()), id: \.offset) { _, item in AgendaRow(item: item, isPast: item.event.isPast(at: agenda.now)) }
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}

	private func openPrivacySettings() {
		guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") else { return }
		NSWorkspace.shared.open(url)
	}
}

private struct AgendaRow: View {
	let item: AgendaItem
	let isPast: Bool

	var body: some View {
		HStack(spacing: 8) {
			Capsule().fill(item.color).frame(width: 4)

			VStack(alignment: .leading, spacing: 1) {
				Text(item.event.title).fontWeight(.medium).lineLimit(2)
				Text(time).font(.callout).foregroundStyle(Look.secondary).monospacedDigit()
			}
		}
		.fixedSize(horizontal: false, vertical: true)
		.opacity(isPast ? 0.5 : 1)
		.accessibilityElement(children: .combine)
		.accessibilityValue(isPast ? "Past" : "")
	}

	private var time: String { item.event.isAllDay ? "All day" : (item.event.start..<item.event.end).formatted(date: .omitted, time: .shortened) }
}
