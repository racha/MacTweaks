import MacTweaksCore
import SwiftUI

struct TeachShapeSheet: View {
	private static let requiredSamples = 3

	let model: AppModel
	let shapes: [Shape]
	let save: (Shape) -> Void

	@State var samples: [[CGPoint]] = []
	@State var name = ""

	@State private var action = PadAction.none
	@State private var wanted = Self.requiredSamples
	@Environment(\.dismiss) private var dismiss

	var body: some View {
		VStack(spacing: 0) {
			VStack(spacing: 14) {
				Text("Teach a shape").font(.title2.weight(.semibold))

				if let obstacle {
					warning(obstacle).fixedSize(horizontal: false, vertical: true)
				} else {
					Text(instruction).multilineTextAlignment(.center)
				}

				drawing

				sampleRow
			}
			.padding([.top, .horizontal], 20)
			.padding(.bottom, 10)

			Form {
				if let conflict = StrokeRecognizer().conflict(samples: samples, with: shapes) {
					warning("This looks a lot like \(conflict.name). The pad may mix them up.")
				}

				TextField("Name", text: $name, prompt: Text("Such as Triangle"))

				ActionPicker(title: "Action", action: $action)
			}
			.formStyle(.grouped)

			Divider()

			footer
		}
		.frame(width: 480, height: 570)
		.sheetTheme()
		.onAppear { model.teachCapture = add }
		.onDisappear { model.teachCapture = nil }
	}

	/// Why drawing can't work right now. Nil when it can.
	private var obstacle: String? {
		if !model.multitouchAvailable { return "MacTweaks can't read the trackpad on this macOS version." }
		if !model.accessibilityGranted { return "MacTweaks needs Accessibility before you can draw. Allow it on the Pad page." }
		if !model.trackpadFound { return "No trackpad found. Connect one to draw." }
		return model.config.enabled ? nil : "Pad is off. Turn it on at the top of the window to draw."
	}

	private var instruction: String {
		if samples.count >= wanted { return "Got it. Give the shape a name and an action." }
		return "Hold \(model.config.activationKey.label) and draw in the middle of the trackpad."
	}

	private func warning(_ message: String) -> some View {
		Label { Text(message) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
	}

	private var drawing: some View {
		let (live, aspect) = (model.padState.stroke, model.padState.aspect)
		return ZStack {
			RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.6))

			if live.isEmpty {
				ShapeThumbnail(points: samples.last ?? [], side: 120).opacity(0.5)
			} else {
				StrokeTrail(points: live, aspect: aspect).stroke(.tint, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
			}
		}
		.frame(width: 150 * PadMetrics.aspect, height: 150)
		.accessibilityLabel("Drawing area")
	}

	private var sampleRow: some View {
		HStack(spacing: 8) {
			ForEach(Array(samples.enumerated()), id: \.offset) { index, sample in
				Button { remove(at: index) } label: { ShapeThumbnail(points: sample, side: 30) }
					.accessibilityLabel("Remove drawing \(index + 1)")
					.help("Remove this drawing")
			}

			Text("\(samples.count) of \(wanted)").monospacedDigit().foregroundStyle(.secondary)
		}
		.frame(height: 38)
	}

	private var footer: some View {
		HStack {
			Button("Add another") { wanted += 1 }.disabled(samples.count < wanted).help("Draw it once more, so the pad knows it better")

			Spacer()

			Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)

			Button("Save") {
				save(Shape(name: trimmedName, action: action, samples: samples))
				dismiss()
			}
			.keyboardShortcut(.defaultAction)
			.disabled(samples.count < Self.requiredSamples || trimmedName.isEmpty)
		}
		.padding(16)
	}

	private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

	private func add(_ stroke: [CGPoint]) {
		if samples.count < wanted { samples.append(stroke) }
	}

	private func remove(at index: Int) {
		samples.remove(at: index)
		wanted = max(Self.requiredSamples, samples.count + 1)
	}
}
