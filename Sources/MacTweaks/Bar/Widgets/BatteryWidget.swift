import AppKit
import IOKit.ps
import MacTweaksCore
import Observation
import SwiftUI

@MainActor
final class BatteryWidget: BarWidget {
	static let unavailable = BatteryState.read() == nil ? "This Mac has no battery." : nil

	let kind = WidgetKind.battery
	var value: String { source.state.map { "\($0.level) percent, \($0.status.lowercased())" } ?? "Unknown" }
	var tile: AnyView { AnyView(BatteryTile(source: source)) }
	var card: AnyView { AnyView(BatteryCard(source: source, openSettings: click)) }

	private let source = BatterySource()

	init(folder: URL) {}

	func start() { source.start() }

	func stop() { source.stop() }

	func click() {
		guard let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") else { return }
		NSWorkspace.shared.open(url)
	}
}

private struct BatteryState {
	private static let low = 10

	var level: Int
	var isCharging: Bool
	var isPluggedIn: Bool
	var minutesLeft: Int?
	var minutesUntilFull: Int?
	/// Percent of the capacity it had when new.
	var health: Int?
	var chargerWatts: Int?

	var isLow: Bool { level <= Self.low && !isPluggedIn }
	var color: Color { isLow ? Look.red : Look.green }
	var status: String { isCharging ? "Charging" : isPluggedIn ? "Plugged in, not charging" : "On battery" }

	/// Nil without a built-in battery.
	static func read() -> BatteryState? {
		guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [AnyObject] else { return nil }

		let sources = list.compactMap { IOPSGetPowerSourceDescription(info, $0 as CFTypeRef)?.takeUnretainedValue() as? [String: Any] }
		guard let battery = sources.first(where: { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }) else { return nil }
		guard let charge = battery[kIOPSCurrentCapacityKey] as? Int, let full = battery[kIOPSMaxCapacityKey] as? Int, full > 0 else { return nil }

		let isCharging = battery[kIOPSIsChargingKey] as? Bool ?? false
		let isPluggedIn = battery[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
		// macOS reports -1 while it is still working the time out, and 0 when it doesn't apply.
		func minutes(_ key: String) -> Int? { (battery[key] as? Int).flatMap { $0 > 0 ? $0 : nil } }
		let charger = isPluggedIn ? IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any] : nil

		return BatteryState(
			level: charge * 100 / full,
			isCharging: isCharging,
			isPluggedIn: isPluggedIn,
			minutesLeft: isPluggedIn ? nil : minutes(kIOPSTimeToEmptyKey),
			minutesUntilFull: isCharging ? minutes(kIOPSTimeToFullChargeKey) : nil,
			health: readHealth(),
			chargerWatts: charger?[kIOPSPowerAdapterWattsKey] as? Int
		)
	}

	/// The power source's own health text says "Check Battery" for good batteries. These two give the number System Settings shows.
	private static func readHealth() -> Int? {
		let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
		guard service != 0 else { return nil }

		defer { IOObjectRelease(service) }
		func capacity(_ key: String) -> Int? { IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int }
		guard let now = capacity("NominalChargeCapacity"), let new = capacity("DesignCapacity"), now > 0, new > 0 else { return nil }

		return min(100, now * 100 / new)
	}
}

@MainActor
@Observable
private final class BatterySource {
	private(set) var state: BatteryState?

	@ObservationIgnored private var changes: CFRunLoopSource?
	@ObservationIgnored private var reading: Task<Void, Never>?

	func start() {
		guard changes == nil else { return }

		// Unretained is safe because `stop` removes the source before the widget goes away.
		changes = IOPSNotificationCreateRunLoopSource({ context in
			guard let context else { return }
			MainActor.assumeIsolated { Unmanaged<BatterySource>.fromOpaque(context).takeUnretainedValue().update() }
		}, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
		if let changes { CFRunLoopAddSource(CFRunLoopGetMain(), changes, .commonModes) }
		update()
	}

	func stop() {
		reading?.cancel()
		if let changes { CFRunLoopRemoveSource(CFRunLoopGetMain(), changes, .commonModes) }
		changes = nil
	}

	private func update() {
		reading?.cancel()
		reading = Task { [weak self] in
			let state = await Task.detached { BatteryState.read() }.value
			if !Task.isCancelled { self?.state = state }
		}
	}
}

private struct BatteryTile: View {
	let source: BatterySource

	@Environment(\.tileSize) private var size

	var body: some View {
		let state = source.state
		let color = state?.color ?? Look.green
		LookRing(share: Double(state?.level ?? 0) / 100, color: color, diameter: size.height * Look.ring, line: size.height * Look.ringLine) {
			VStack(spacing: 0) {
				if Look.isRoomy(size) { Image(systemName: "laptopcomputer").font(.system(size: size.height * 0.2, weight: .semibold)) }

				// Without the sign, 100 fits into the ring on a small Dock.
				Text(state.map { Look.isRoomy(size) ? "\($0.level)%" : "\($0.level)" } ?? "–").font(Look.font(0.18, of: size)).monospacedDigit().lineLimit(1).fixedSize()
			}
			.foregroundStyle(state?.isLow == true ? Look.red : .white)
		}
		.overlay(alignment: .top) {
			if state?.isCharging == true {
				Image(systemName: "bolt.fill").font(.system(size: size.height * 0.19, weight: .black)).foregroundStyle(color).padding(.horizontal, size.height * 0.04).background { Capsule().blendMode(.destinationOut) }.offset(y: -size.height * 0.07)
			}
		}
		// The bolt cuts a gap into the ring, so the tile and its light show through.
		.compositingGroup()
		.frame(maxWidth: .infinity, maxHeight: .infinity)
	}
}

/// A card's title and value at its two edges. `LabeledContent` only does that inside a form.
struct ValueRow: View {
	let title: String
	let value: String

	var body: some View {
		HStack {
			Text(title).foregroundStyle(Look.secondary)
			Spacer()
			Text(value).fontWeight(.medium).monospacedDigit()
		}
		.accessibilityElement(children: .combine)
	}
}

private struct BatteryCard: View {
	let source: BatterySource
	let openSettings: () -> Void

	var body: some View {
		let color = source.state?.color ?? Look.green
		LookCard(kind: .battery, tint: color, width: 260) {
			if let state = source.state {
				VStack(alignment: .leading, spacing: 6) {
					HStack(alignment: .firstTextBaseline, spacing: 8) {
						LookValue(text: "\(state.level)%")
						Text(state.status).font(.callout).foregroundStyle(Look.secondary)
					}
					.accessibilityElement(children: .combine)

					LookBar(share: Double(state.level) / 100, color: color)
				}

				VStack(spacing: 6) {
					if let minutes = state.minutesLeft { ValueRow(title: "Time left", value: duration(minutes)) }
					if let minutes = state.minutesUntilFull { ValueRow(title: "Full in", value: duration(minutes)) }
					if let health = state.health { ValueRow(title: "Health", value: "\(health)%") }
					if let watts = state.chargerWatts { ValueRow(title: "Charger", value: "\(watts) W") }
				}
			} else {
				LookNote(text: "The battery can't be read right now.")
			}

			Button("Open Battery settings", action: openSettings).buttonStyle(LookCapsuleStyle(isWide: true))
		}
	}

	private func duration(_ minutes: Int) -> String { Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)) }
}
