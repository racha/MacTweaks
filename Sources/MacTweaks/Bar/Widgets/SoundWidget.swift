import AppKit
import CoreAudio
import MacTweaksCore
import Observation
import SwiftUI

@MainActor
final class SoundWidget: BarWidget {
	let kind = WidgetKind.sound
	var tile: AnyView { AnyView(SoundTile(sound: sound)) }
	var card: AnyView { AnyView(SoundCard(sound: sound)) }

	var value: String {
		let level = sound.state.level.map { "\($0.percent) percent" } ?? "no volume control"
		return [sound.state.isMuted ? "muted" : nil, level].compactMap { $0 }.joined(separator: ", ")
	}

	private let sound = Sound()

	init(folder: URL) {}

	func start() { sound.start() }
	func stop() { sound.stop() }
	func click() { if sound.state.canMute { sound.setMuted(!sound.state.isMuted) } else { NSSound.beep() } }
}

private struct SoundState: Equatable {
	/// Nil when the output has no volume of its own.
	var level: Double?
	var isMuted = false
	var canMute = false
	var output: AudioObjectID?
	var outputs: [OutputDevice] = []

	static func read() -> SoundState {
		SoundState(level: Volume.level(), isMuted: Volume.isMuted, canMute: Volume.canMute, output: Volume.output, outputs: Volume.outputs())
	}
}

/// All calls to Core Audio, which can take a while, for example with Bluetooth. Everything runs in order on its queue.
private final class SoundDriver: @unchecked Sendable {
	private let queue = DispatchQueue(label: "app.mactweaks.sound-widget", qos: .userInitiated)
	private let watcher = Volume.Watcher() // on the queue
	private lazy var levels = LevelControl(queue: queue, read: Volume.level) { Volume.set($0); return true } // set up on the main thread

	/// `onChange` gets the state now and after each change, on the main thread.
	func start(onChange: @escaping @MainActor (SoundState) -> Void) {
		queue.async { [self] in
			watcher.start { [weak self] in self?.read(onChange) }
			read(onChange)
		}
	}

	func stop() { queue.async { [self] in watcher.stop() } }

	func setLevel(_ level: Double) { levels.set(level) }
	func setMuted(_ isMuted: Bool) { queue.async { Volume.isMuted = isMuted } }
	func setOutput(_ output: AudioObjectID) { queue.async { Volume.output = output } }

	func read(_ completion: @escaping @MainActor (SoundState) -> Void) {
		queue.async { [self] in
			let state = SoundState.read()
			watcher.follow(state.output)
			DispatchQueue.main.async { completion(state) }
		}
	}
}

/// The state of the current output.
@MainActor
@Observable
private final class Sound {
	private(set) var state = SoundState()

	@ObservationIgnored private let driver = SoundDriver()
	@ObservationIgnored private var isRunning = false
	@ObservationIgnored private var isDragging = false

	func start() {
		guard !isRunning else { return }

		isRunning = true
		driver.start { [weak self] in self?.take($0) }
	}

	func stop() {
		isRunning = false
		isDragging = false
		driver.stop()
	}

	func setLevel(_ level: Double) {
		state.level = level
		driver.setLevel(level)
	}

	func setDragging(_ isDragging: Bool) {
		self.isDragging = isDragging
		if !isDragging { refresh() }
	}

	func setMuted(_ isMuted: Bool) {
		driver.setMuted(isMuted)
		refresh()
	}

	func setOutput(_ output: AudioObjectID) {
		driver.setOutput(output)
		refresh()
	}

	/// Also puts a control back when the output refused the change.
	private func refresh() { driver.read { [weak self] in self?.take($0) } }

	private func take(_ new: SoundState) {
		guard isRunning else { return }

		var new = new
		// What was read lags behind the finger and would pull the slider back.
		if isDragging, new.output == state.output { new.level = state.level }
		if new != state { state = new }
	}
}

extension Double {
	fileprivate var percent: Int { Int((self * 100).rounded()) }
}

private struct SoundTile: View {
	let sound: Sound

	@Environment(\.tileSize) private var size

	var body: some View {
		let (level, isMuted) = (sound.state.level, sound.state.isMuted)

		LookRing(share: level ?? 0, color: isMuted ? .gray : Look.blue, diameter: size.height * Look.ring, line: size.height * Look.ringLine) {
			VStack(spacing: 0) {
				// The waves dim with the level, so the symbol keeps its width.
				Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.3.fill", variableValue: level ?? 1).font(.system(size: size.height * (showsPercent ? 0.22 : 0.3), weight: .semibold))

				if let level, showsPercent { Text("\(level.percent)%").font(Look.font(0.18, of: size)).monospacedDigit().lineLimit(1).fixedSize() }
			}
			.foregroundStyle(isMuted ? Look.secondary : .white)
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
	}

	private var showsPercent: Bool { sound.state.level != nil && Look.isRoomy(size) }
}

private struct SoundCard: View {
	let sound: Sound

	var body: some View {
		let state = sound.state

		LookCard(kind: .sound, tint: Look.blue) {
			VStack(alignment: .leading, spacing: 6) {
				HStack {
					if let level = state.level { LookValue(text: "\(level.percent)%").foregroundStyle(state.isMuted ? Look.secondary : .white) }

					Spacer()

					Button(state.isMuted ? "Unmute" : "Mute") { sound.setMuted(!state.isMuted) }.buttonStyle(LookCapsuleStyle(tint: state.isMuted ? Look.blue : nil)).disabled(!state.canMute)
				}

				Slider(value: Binding { state.level ?? 0 } set: { sound.setLevel($0) }, in: 0...1) { Text("Volume") } onEditingChanged: { sound.setDragging($0) }
					.labelsHidden()
					.disabled(state.level == nil)

				if state.level == nil { LookNote(text: "This output has no volume control.") }

				if !state.canMute { LookNote(text: "This output can't be muted from the Mac.") }
			}

			VStack(alignment: .leading, spacing: 6) {
				Text("Output").font(.callout).foregroundStyle(Look.secondary).accessibilityAddTraits(.isHeader)

				if state.outputs.isEmpty { LookNote(text: "No output found.") }

				ForEach(state.outputs) { output in
					let isCurrent = output.id == state.output
					Button { sound.setOutput(output.id) } label: { OutputLabel(name: output.name, isCurrent: isCurrent) }
						.buttonStyle(LookCapsuleStyle(tint: isCurrent ? Look.blue : nil, isWide: true))
						.accessibilityAddTraits(isCurrent ? .isSelected : [])
				}
			}
		}
	}
}

private struct OutputLabel: View {
	let name: String
	let isCurrent: Bool

	var body: some View {
		HStack {
			Text(name).truncationMode(.middle)

			Spacer()

			if isCurrent { Image(systemName: "checkmark").accessibilityHidden(true) }
		}
		.padding(.horizontal, 8)
	}
}
