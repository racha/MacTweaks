import AppKit
import MacTweaksCore
import Observation
import SwiftUI

@MainActor
final class ActivityWidget: BarWidget {
	let kind = WidgetKind.activity
	var value: String { "Processor \(percent(monitor.rates.cpu)), memory \(percent(monitor.memory?.share))" }
	var tile: AnyView { AnyView(ActivityTile(monitor: monitor)) }
	var card: AnyView { AnyView(ActivityCard(monitor: monitor, openActivityMonitor: click)) }

	private let monitor = ActivityMonitor()

	init(folder: URL) {}

	func start() { monitor.start() }

	func stop() { monitor.stop() }

	func click() {
		guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") else { return }
		NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
	}
}

private func percent(_ share: Double?) -> String { share.map { "\(Int(($0 * 100).rounded()))%" } ?? "–" }

private struct MemoryUse {
	var used: UInt64
	let total = ProcessInfo.processInfo.physicalMemory

	var share: Double { Double(used) / Double(total) }
}

@MainActor
@Observable
private final class ActivityMonitor {
	private static let interval = Duration.seconds(2)
	/// The second sample comes sooner, so the Dock doesn't show "–" for long each time it opens.
	private static let firstInterval = Duration.seconds(0.5)

	private(set) var rates = ActivityRates()
	private(set) var memory: MemoryUse?

	@ObservationIgnored private var sampling: Task<Void, Never>?

	func start() {
		guard sampling == nil else { return }

		sampling = Task { [weak self] in
			var last: ActivitySample?
			while !Task.isCancelled {
				let (sample, memory) = await Task.detached(priority: .utility) { (SystemCounters.sample(), SystemCounters.memory()) }.value
				guard !Task.isCancelled else { return }

				self?.show(last.map(sample.rates), memory)
				let isFirst = last == nil
				last = sample
				try? await Task.sleep(for: isFirst ? Self.firstInterval : Self.interval)
			}
		}
	}

	func stop() {
		sampling?.cancel()
		sampling = nil
	}

	/// One sample alone says nothing about the processor. Until the second, the last numbers stay, so nothing flickers when the Dock opens.
	private func show(_ rates: ActivityRates?, _ memory: MemoryUse?) {
		self.memory = memory
		guard let rates else { return }

		self.rates = rates
	}
}

private enum SystemCounters {
	/// Each call to `mach_host_self` adds a reference that nobody gives back.
	private static let host = mach_host_self()

	static func sample() -> ActivitySample { ActivitySample(time: .now, cores: cores(), traffic: traffic()) }

	/// Activity Monitor's "Memory Used": app memory, wired and compressed.
	static func memory() -> MemoryUse? {
		var stats = vm_statistics64()
		var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
		let result = withUnsafeMutablePointer(to: &stats) { stats in
			stats.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) }
		}
		guard result == KERN_SUCCESS else { return nil }

		let app = UInt64(stats.internal_page_count) - min(UInt64(stats.internal_page_count), UInt64(stats.purgeable_count))
		return MemoryUse(used: (app + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * UInt64(vm_kernel_page_size))
	}

	private static func cores() -> [ActivitySample.Core] {
		var coreCount: natural_t = 0
		var info: processor_info_array_t?
		var infoCount: mach_msg_type_number_t = 0
		guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &coreCount, &info, &infoCount) == KERN_SUCCESS, let info else { return [] }

		defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride)) }
		return (0..<Int(coreCount)).map { core in
			func ticks(_ state: Int32) -> UInt32 { UInt32(bitPattern: info[core * Int(CPU_STATE_MAX) + Int(state)]) }
			return .init(busy: ticks(CPU_STATE_USER) &+ ticks(CPU_STATE_SYSTEM) &+ ticks(CPU_STATE_NICE), idle: ticks(CPU_STATE_IDLE))
		}
	}

	private static func traffic() -> [Int: ActivitySample.Traffic] {
		var path = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
		var length = 0
		guard sysctl(&path, u_int(path.count), nil, &length, nil, 0) == 0 else { return [:] }

		var bytes = [UInt8](repeating: 0, count: length)
		guard sysctl(&path, u_int(path.count), &bytes, &length, nil, 0) == 0 else { return [:] }

		var traffic: [Int: ActivitySample.Traffic] = [:]
		bytes.withUnsafeBytes { buffer in
			var offset = 0
			while offset + MemoryLayout<if_msghdr>.size <= length {
				let header = buffer.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
				guard header.ifm_msglen > 0 else { return }

				if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
					let message = buffer.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
					if counts(message) { traffic[Int(message.ifm_index)] = .init(received: message.ifm_data.ifi_ibytes, sent: message.ifm_data.ifi_obytes) }
				}
				offset += Int(header.ifm_msglen)
			}
		}
		return traffic
	}

	/// VPN tunnels and bridges pass their bytes on through another interface, which would count them twice.
	private static func counts(_ message: if_msghdr2) -> Bool {
		let active = IFF_UP | IFF_RUNNING
		return message.ifm_flags & active == active && message.ifm_flags & (IFF_LOOPBACK | IFF_POINTOPOINT) == 0 && Int32(message.ifm_data.ifi_type) != IFT_BRIDGE
	}
}

private struct ActivityTile: View {
	let monitor: ActivityMonitor

	@Environment(\.tileSize) private var size

	var body: some View {
		HStack(spacing: size.height * 0.12) {
			CoreBars(cores: monitor.rates.cores)

			VStack(alignment: .leading, spacing: 0) {
				line("CPU", monitor.rates.cpu)
				line("RAM", monitor.memory?.share)
			}
			.fixedSize()
		}
		.padding(size.height * 0.14)
		.frame(maxWidth: .infinity, maxHeight: .infinity)
	}

	private func line(_ title: String, _ share: Double?) -> some View {
		HStack(spacing: size.height * 0.06) {
			Text(title).font(Look.detail(size)).foregroundStyle(Look.secondary)
			Text(percent(share)).font(Look.font(0.24, of: size)).foregroundStyle(.white).monospacedDigit()
		}
	}
}

/// Drawn at once, because separate views would be laid out again on every frame while icons magnify.
private struct CoreBars: View {
	let cores: [Double]

	var body: some View {
		Canvas { context, size in
			// Before the first measurement the bars are there, but empty.
			let loads = cores.isEmpty ? Array(repeating: 0, count: ProcessInfo.processInfo.activeProcessorCount) : cores
			let step = size.width / (Double(loads.count) - 0.3), width = step * 0.7, corner = min(width / 2, 4)
			for (index, load) in loads.enumerated() {
				let track = CGRect(x: Double(index) * step, y: 0, width: width, height: size.height)
				let height = max(2, size.height * min(1, load))
				context.fill(Path(roundedRect: track, cornerRadius: corner), with: .color(.white.opacity(0.12)))
				context.fill(Path(roundedRect: CGRect(x: track.minX, y: size.height - height, width: width, height: height), cornerRadius: corner), with: .color(color(load)))
			}
		}
	}

	private func color(_ load: Double) -> Color { load < 0.5 ? Look.green : load < 0.8 ? Look.orange : Look.red }
}

private struct ActivityCard: View {
	private static let barHeight = 44.0

	let monitor: ActivityMonitor
	let openActivityMonitor: () -> Void

	var body: some View {
		LookCard(kind: .activity, tint: Look.green) {
			VStack(alignment: .leading, spacing: 6) {
				HStack(alignment: .firstTextBaseline, spacing: 8) {
					LookValue(text: percent(monitor.rates.cpu))
					Text("Processor").font(.callout).foregroundStyle(Look.secondary)
				}
				.accessibilityElement(children: .combine)

				CoreBars(cores: monitor.rates.cores)
					.frame(height: Self.barHeight)
					.accessibilityElement()
					.accessibilityLabel("Cores")
					.accessibilityValue(monitor.rates.cores.map(percent).joined(separator: ", "))
			}

			VStack(alignment: .leading, spacing: 6) {
				ValueRow(title: "Memory", value: monitor.memory.map { "\(size($0.used, .memory)) of \(size($0.total, .memory))" } ?? "–")
				LookBar(share: monitor.memory?.share ?? 0, color: Look.green)
			}

			VStack(spacing: 6) {
				ValueRow(title: "Download", value: speed(monitor.rates.down))
				ValueRow(title: "Upload", value: speed(monitor.rates.up))
			}

			Button("Open Activity Monitor", action: openActivityMonitor).buttonStyle(LookCapsuleStyle(isWide: true))
		}
	}

	private func size(_ bytes: UInt64, _ style: ByteCountFormatStyle.Style) -> String { Int64(bytes).formatted(.byteCount(style: style)) }

	private func speed(_ bytes: Double?) -> String { bytes.map { "\(Int64($0).formatted(.byteCount(style: .decimal, spellsOutZero: false)))/s" } ?? "–" }
}
