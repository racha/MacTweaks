import IOKit.pwr_mgt
import MacTweaksCore
import SwiftUI

@MainActor
final class KeepAwakeWidget: BarWidget {
	let kind = WidgetKind.keepAwake
	var value: String { model.value }
	var tile: AnyView { AnyView(KeepAwakeTile(model: model)) }
	var card: AnyView { AnyView(KeepAwakeCard(model: model)) }

	private let model = KeepAwake()

	init(folder: URL) {}

	func start() { model.isActive = true }

	func stop() {
		model.turnOff()
		model.isActive = false
	}

	func click() { model.isOn ? model.turnOff() : model.turnOn() }
}

@MainActor
@Observable
private final class KeepAwake {
	/// Stays idle while on until turned off.
	private(set) var countdown = Countdown()
	private(set) var hasFailed = false
	private var assertion: IOPMAssertionID?

	/// Between `start` and `stop` of the widget. Nothing would turn it off outside of it.
	@ObservationIgnored var isActive = false
	@ObservationIgnored private lazy var endTimer = EndTimer { [weak self] in self?.settle() }

	var isOn: Bool { assertion != nil }
	var end: Date? { if case .running(let end) = countdown.state { end } else { nil } }

	var value: String {
		guard isOn else { return hasFailed ? "Couldn't turn on" : "Off" }

		return end.map { "On until \($0.formatted(date: .omitted, time: .shortened))" } ?? "On until you turn it off"
	}

	func turnOn(for length: TimeInterval? = nil) {
		guard isActive else { return }

		if assertion == nil {
			var id = IOPMAssertionID(0)
			let type = kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString
			hasFailed = IOPMAssertionCreateWithName(type, IOPMAssertionLevel(kIOPMAssertionLevelOn), "MacTweaks Keep Awake" as CFString, &id) != kIOReturnSuccess
			guard !hasFailed else { return }

			assertion = id
		}
		if let length { countdown.start(length, at: .now) } else { countdown.stop() }
		endTimer.set(end)
	}

	func turnOff() {
		if let assertion { IOPMAssertionRelease(assertion) }
		assertion = nil
		hasFailed = false
		countdown.stop()
		endTimer.set(nil)
	}

	private func settle() { countdown.settle(at: .now) ? turnOff() : endTimer.set(end) }
}

private struct KeepAwakeTile: View {
	let model: KeepAwake

	@Environment(\.tileSize) private var size

	var body: some View {
		VStack(spacing: size.height * 0.02) {
			LookCircle(symbol: WidgetKind.keepAwake.symbol, diameter: size.height * (model.end == nil ? 0.76 : 0.56), fill: model.isOn ? Look.orange : Look.control)

			if let end = model.end {
				TimelineView(.periodic(from: end - model.countdown.length, by: 60)) { Text(left(at: $0.date)).font(Look.font(0.2, of: size)).foregroundStyle(.white).monospacedDigit().lineLimit(1).fixedSize() }
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
	}

	/// In minutes, so the tile only changes once a minute.
	private func left(at now: Date) -> String {
		let minutes = (model.countdown.seconds(at: now) + 59) / 60
		return minutes < 60 ? "\(minutes) min" : String(format: "%d:%02d h", minutes / 60, minutes % 60)
	}
}

private struct KeepAwakeCard: View {
	private static let lengths: [(title: String, seconds: TimeInterval?)] = [("30 min", 1800), ("1 h", 3600), ("2 h", 7200), ("Until off", nil)]

	let model: KeepAwake

	var body: some View {
		LookCard(kind: .keepAwake, tint: Look.orange, width: 300) {
			HStack {
				VStack(alignment: .leading, spacing: 0) {
					if let end = model.end { Text(timerInterval: end - model.countdown.length...end).font(.system(size: 32, weight: .bold, design: .rounded)).monospacedDigit().accessibilityLabel("Time left") } else { LookValue(text: model.isOn ? "On" : "Off") }

					if model.isOn || model.hasFailed { LookNote(text: model.value) }
				}

				Spacer()

				if model.isOn { Button("Turn off", action: model.turnOff).buttonStyle(LookCapsuleStyle(tint: Look.orange)) }
			}

			HStack(spacing: 6) {
				ForEach(Self.lengths, id: \.title) { title, seconds in Button(title) { model.turnOn(for: seconds) }.buttonStyle(LookCapsuleStyle(isWide: true)) }
			}

			if model.hasFailed { LookNote(text: "macOS refused, so your Mac can still go to sleep. Try again.", color: Look.red) }

			LookNote(text: "Keeps the display on too. Closing the lid still puts your Mac to sleep.")
		}
	}
}
