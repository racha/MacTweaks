import MacTweaksCore
import SwiftUI

@MainActor
final class TimerWidget: BarWidget {
	let kind = WidgetKind.timer
	let cardTakesKeyboard = true
	var value: String { model.value }
	var tile: AnyView { AnyView(TimerTile(model: model)) }
	var card: AnyView { AnyView(TimerCard(model: model)) }

	private let model = TimerModel()

	init(folder: URL) {}

	func start() { model.activate() }
	func stop() { model.deactivate() }
	func click() { model.toggle() }
	func controls(in size: CGSize) -> [TileControl] { model.controls(in: size) }
}

@MainActor
@Observable
private final class TimerModel {
	private static let savedKey = "barTimer"

	private(set) var countdown: Countdown
	/// Between `start` and `stop` of the widget. Nothing moves or sounds outside of it.
	private(set) var isActive = false

	@ObservationIgnored private lazy var endTimer = EndTimer { [weak self] in self?.settle() }
	@ObservationIgnored private let endSound = NSSound(named: "Glass")

	init() { countdown = UserDefaults.standard.data(forKey: Self.savedKey).flatMap { try? JSONDecoder().decode(Countdown.self, from: $0) } ?? Countdown() }

	var value: String {
		let left = Duration.seconds(countdown.seconds(at: .now)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
		return switch countdown.state {
		case .idle: "Not running"
		case .running: "\(left) left"
		case .paused: "Paused, \(left) left"
		case .finished: "Time is up"
		}
	}

	func activate() {
		guard !isActive else { return }

		isActive = true
		// No sound for an end that passed while MacTweaks was closed.
		_ = countdown.settle(at: .now)
		changed()
	}

	func deactivate() {
		isActive = false
		endTimer.set(nil)
	}

	func toggle() {
		guard !settle() else { return }

		countdown.toggle(at: .now)
		changed()
	}

	func begin(_ length: TimeInterval) {
		countdown.start(length, at: .now)
		changed()
	}

	func end() {
		countdown.stop()
		changed()
	}

	@discardableResult
	private func settle() -> Bool {
		let hasEnded = countdown.settle(at: .now)
		changed()
		if hasEnded, isActive { endSound?.play() }
		return hasEnded
	}

	private func changed() {
		UserDefaults.standard.set(try? JSONEncoder().encode(countdown), forKey: Self.savedKey)
		guard isActive, case .running(let end) = countdown.state else { return endTimer.set(nil) }

		endTimer.set(end)
	}
}

/// Redraws each time a second is over, and only while the timer runs.
private struct Ticking<Content: View>: View {
	let model: TimerModel
	@ViewBuilder let content: (Date) -> Content

	var body: some View {
		if model.isActive, case .running(let end) = model.countdown.state {
			TimelineView(.periodic(from: end - model.countdown.length, by: 1)) { content($0.date) }
		} else {
			content(.now)
		}
	}
}

/// The tile's buttons. The one that starts a length has its minutes as the name.
private enum TimerButton {
	static let more = "more", toggle = "toggle", stop = "stop", done = "done"
	static let presets = [5, 10, 25]
}

extension TimerModel {
	func controls(in size: CGSize) -> [TileControl] {
		let side = size.height * Look.button, top = (size.height - side) / 2
		func control(_ id: String, _ title: String, x: Double, opensCard: Bool = false, action: @escaping @MainActor () -> Void = {}) -> TileControl {
			TileControl(id: id, title: title, frame: CGRect(x: x, y: top, width: side, height: side), opensCard: opensCard, action: action)
		}
		let last = size.width - size.height * 0.1 - side, beforeLast = last - size.height * 0.08 - side

		switch countdown.state {
		case .idle:
			let count = Double(TimerButton.presets.count + 1)
			let gap = (size.width - count * side) / (count + 1)
			func x(_ index: Int) -> Double { gap + Double(index) * (side + gap) }
			return TimerButton.presets.enumerated().map { index, minutes in
				control("\(minutes)", "Start \(minutes) minutes", x: x(index)) { [weak self] in self?.begin(TimeInterval(minutes * 60)) }
			} + [control(TimerButton.more, "Other length", x: x(TimerButton.presets.count), opensCard: true)]
		case .running, .paused:
			let isPaused = if case .paused = countdown.state { true } else { false }
			return [
				control(TimerButton.toggle, isPaused ? "Continue" : "Pause", x: beforeLast) { [weak self] in self?.toggle() },
				control(TimerButton.stop, "Stop", x: last) { [weak self] in self?.end() },
			]
		case .finished:
			return [control(TimerButton.done, "Done", x: last) { [weak self] in self?.end() }]
		}
	}
}

private struct TimerTile: View {
	let model: TimerModel

	@Environment(\.tileSize) private var size

	var body: some View {
		let controls = model.controls(in: size)
		ZStack(alignment: .leading) {
			status.padding(.leading, size.height * Look.padding).frame(width: controls.first?.frame.minX, alignment: .leading)

			ForEach(controls) { control in
				LookTileButton(control: control, tint: Look.orange, isMain: isMain(control.id)) { label(control.id, side: control.frame.width) }
			}
		}
		.frame(width: size.width, height: size.height, alignment: .leading)
	}

	@ViewBuilder private var status: some View {
		switch model.countdown.state {
		case .idle: EmptyView()
		case .running: Ticking(model: model) { TimerStatus(countdown: model.countdown, date: $0) }
		case .paused: TimerStatus(countdown: model.countdown, date: .now).opacity(0.5)
		case .finished:
			HStack(spacing: size.height * 0.14) {
				FinishedBell(isActive: model.isActive)

				Text("Time is up").font(Look.title(size)).foregroundStyle(.white).lineLimit(1)
			}
			.padding(.leading, size.height * 0.1)
		}
	}

	@ViewBuilder private func label(_ id: String, side: Double) -> some View {
		let symbolFont = Font.system(size: side * 0.42, weight: .bold)
		switch id {
		case TimerButton.more: Image(systemName: "plus").font(symbolFont)
		case TimerButton.toggle: Image(systemName: isPaused ? "play.fill" : "pause.fill").font(symbolFont)
		case TimerButton.stop: Image(systemName: "stop.fill").font(symbolFont)
		case TimerButton.done: Image(systemName: "checkmark").font(symbolFont)
		default: MinutesLabel(minutes: id)
		}
	}

	private var isPaused: Bool { if case .paused = model.countdown.state { true } else { false } }

	private func isMain(_ id: String) -> Bool { [TimerButton.toggle, TimerButton.done, minutes(of: model.countdown)].contains(id) }
}

private func minutes(of countdown: Countdown) -> String { "\(Int(countdown.length / 60))" }

private struct MinutesLabel: View {
	let minutes: String

	@Environment(\.tileSize) private var size

	var body: some View {
		VStack(spacing: -size.height * 0.05) {
			Text(minutes).font(Look.font(0.28, of: size))
			if Look.isRoomy(size) { Text("min").font(Look.font(0.175, of: size, .semibold)).opacity(0.75) }
		}
		.lineLimit(1)
		.fixedSize()
	}
}

/// The chosen length in a ring, then the time left.
private struct TimerStatus: View {
	let countdown: Countdown
	let date: Date

	@Environment(\.tileSize) private var size

	var body: some View {
		HStack(spacing: size.height * 0.08) {
			LookRing(share: countdown.left(at: date) / countdown.length, color: Look.orange, diameter: size.height * 0.76, line: size.height * Look.ringLine) { MinutesLabel(minutes: minutes(of: countdown)) }

			Text(countdown.text(at: date)).font(Look.font(0.34, of: size)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).padding(.trailing, size.height * 0.1)
		}
		.foregroundStyle(.white)
	}
}

private struct FinishedBell: View {
	let isActive: Bool

	@Environment(\.tileSize) private var size
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	var body: some View {
		let bell = Image(systemName: "bell.fill").font(.system(size: size.height * 0.46)).foregroundStyle(Look.orange)
		if isActive, !reduceMotion {
			bell.phaseAnimator([1, 0.3]) { $0.opacity($1) } animation: { _ in .easeInOut(duration: 0.6) }
		} else {
			bell
		}
	}
}

private struct TimerCard: View {
	private static let presets = [1, 5, 10, 25]

	let model: TimerModel

	@State private var ownMinutes = ""

	var body: some View {
		let ownLength = Countdown.length(from: ownMinutes)
		LookCard(kind: .timer, tint: Look.orange) {
			if model.countdown.state != .idle { status }

			HStack(spacing: 6) {
				ForEach(Self.presets, id: \.self) { minutes in
					Button("\(minutes) min") { model.begin(TimeInterval(minutes * 60)) }.buttonStyle(LookCapsuleStyle(isWide: true))
				}
			}

			HStack(spacing: 6) {
				TextField("Own length in minutes", text: $ownMinutes).lookField().onSubmit(startOwn)

				Button("Start", action: startOwn).buttonStyle(LookCapsuleStyle(tint: ownLength == nil ? nil : Look.orange)).disabled(ownLength == nil)
			}

			if !ownMinutes.isEmpty, ownLength == nil { LookNote(text: "Type whole minutes from \(Countdown.minutes.lowerBound) to \(Countdown.minutes.upperBound).") }
		}
	}

	private var status: some View {
		HStack(spacing: 14) {
			Ticking(model: model) { date in
				LookRing(share: model.countdown.left(at: date) / model.countdown.length, color: Look.orange, diameter: 104, line: 8) {
					if model.countdown.state == .finished {
						Image(systemName: "bell.fill").font(.system(size: 34)).foregroundStyle(Look.orange).accessibilityHidden(true)
					} else {
						LookValue(text: model.countdown.text(at: date)).padding(.horizontal, 14)
					}
				}
			}

			VStack(alignment: .leading, spacing: 6) {
				switch model.countdown.state {
				case .running: Button("Pause", action: model.toggle).buttonStyle(LookCapsuleStyle(tint: Look.orange, isWide: true))
				case .paused: Button("Continue", action: model.toggle).buttonStyle(LookCapsuleStyle(tint: Look.orange, isWide: true))
				case .finished: Text("Time is up").font(.title2.weight(.semibold))
				case .idle: EmptyView()
				}

				if model.countdown.state == .finished {
					Button("Done", action: model.end).buttonStyle(LookCapsuleStyle(tint: Look.orange, isWide: true))
				} else {
					Button("Stop", action: model.end).buttonStyle(LookCapsuleStyle(isWide: true))
				}
			}
		}
	}

	private func startOwn() {
		guard let length = Countdown.length(from: ownMinutes) else { return }

		model.begin(length)
		ownMinutes = ""
	}
}
