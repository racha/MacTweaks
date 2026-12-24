import MacTweaksCore
import SwiftUI

struct PadPane: View {
	@Bindable var model: AppModel
	@Environment(\.allowAccessibility) private var allowAccessibility

	var body: some View {
		VStack(spacing: 0) {
			StatusLine(text: status.text, color: status.color)

			form
		}
		.navigationTitle("Pad")
	}

	private var status: (text: String, color: Color) {
		if let problem = MenuBarController.padProblem(in: model) { return (problem, .orange) }
		return model.config.enabled ? ("Ready. Hold \(model.config.activationKey.label) to use the pad.", .green) : ("Pad is off.", .gray)
	}

	private var form: some View {
		Form {
			problem

			ActivationKeySection(activationKey: $model.config.activationKey)

			Section("On-screen indicator") {
				Picker("Show", selection: $model.config.indicatorMode) {
					Text("Small indicator").tag(IndicatorMode.indicator)
					Text("Whole pad").tag(IndicatorMode.wholePad)
					Text("Nothing").tag(IndicatorMode.none)
				}

				if model.config.indicatorMode != .none {
					Picker("Position", selection: $model.config.indicatorPlacement) {
						Text("Bottom of the screen").tag(IndicatorPlacement.bottomOfScreen)
						Text("Beside the pointer").tag(IndicatorPlacement.besidePointer)
					}
				}
			}

			Section {
				Toggle(isOn: $model.config.haptics) {
					Text("Vibrations")
					Text("Feel buttons, sliders and shapes under your finger.")
				}

				if model.config.haptics {
					HapticSlider(
						title: "Strength", ends: ("Light", "Strong"), names: ["Lightest", "Light", "Medium", "Strong", "Strongest"],
						value: $model.config.hapticStrength
					)

					HapticSlider(
						title: "Bumps while sliding", ends: ("Fewer", "More"), names: ["Fewest", "Fewer", "Medium", "More", "Most"],
						value: $model.config.hapticSpacing
					)
				}

				Toggle(isOn: $model.config.volumeSound) {
					Text("Volume sound")
					Text("Play the macOS volume sound when you change the volume.")
				}
			}
		}
		.formStyle(.grouped)
	}

	/// What keeps the pad from working.
	@ViewBuilder
	private var problem: some View {
		if !model.multitouchAvailable {
			ProblemSection(title: "This macOS version isn't supported", message: "MacTweaks can't read the trackpad here.") {}
		} else if !model.accessibilityGranted {
			ProblemSection(title: "MacTweaks needs Accessibility", message: "Allow MacTweaks in Privacy & Security. The pad starts working right away.") {
				Button("Allow Accessibility…", action: allowAccessibility).buttonStyle(.borderedProminent)
			}
		} else if !model.trackpadFound {
			ProblemSection(title: "No trackpad found", message: "Connect a trackpad to use the pad.") {}
		}
	}
}

/// How a part of MacTweaks is doing, at the top of its page.
struct StatusLine: View {
	let text: String
	let color: Color

	var body: some View {
		HStack(spacing: 6) {
			Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
			Text(text).foregroundStyle(.secondary)
		}
		.frame(maxWidth: .infinity, alignment: .leading)
		.padding(.horizontal, 30)
		.padding(.top, 8)
	}
}

private struct ActivationKeySection: View {
	/// In the order of a Mac keyboard.
	private static let kinds: [ModifierKind] = [.control, .option, .shift, .command, .fn]

	@Binding var activationKey: ActivationKey

	var body: some View {
		Section(activationKey.keys.count == 1 ? "Hold this key" : "Hold these keys together") {
			HStack(spacing: 8) {
				ForEach(Self.kinds, id: \.self) { kind in KeyCap(kind: kind, isOn: isOn(kind), isLast: activationKey.keys.map(\.kind) == [kind]) }
			}
			.padding(.vertical, 2)

			ForEach(Self.kinds.filter { $0 != .fn }, id: \.self) { kind in
				if let index = activationKey.keys.firstIndex(where: { $0.kind == kind }) {
					Picker("\(kind.title) key", selection: side(at: index)) {
						ForEach([KeySide.left, .right, .either], id: \.self) { Text($0.title) }
					}
					.pickerStyle(.segmented)
				}
			}
		}
	}

	private func isOn(_ kind: ModifierKind) -> Binding<Bool> {
		Binding { activationKey.keys.contains { $0.kind == kind } } set: { isOn in
			var keys = activationKey.keys.filter { $0.kind != kind }
			if isOn { keys.append(ModifierKey(kind: kind)) }
			if !keys.isEmpty { activationKey.keys = keys }
		}
	}

	private func side(at index: Int) -> Binding<KeySide> {
		Binding { activationKey.keys.indices.contains(index) ? activationKey.keys[index].side : .either } set: { activationKey.keys[index].side = $0 }
	}
}

private struct KeyCap: View {
	let kind: ModifierKind
	@Binding var isOn: Bool
	/// The only chosen key can't be switched off.
	let isLast: Bool

	var body: some View {
		let shape = RoundedRectangle(cornerRadius: 9)
		Button { isOn.toggle() } label: {
			VStack(spacing: 3) {
				Group { if kind == .fn { Image(systemName: "globe") } else { Text(kind.symbol) } }.font(.title3).frame(height: 20)
				Text(kind == .fn ? kind.symbol : kind.title.lowercased()).font(.caption)
			}
			.frame(maxWidth: .infinity, minHeight: 52)
			.foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
			.surface(.control(isOn: isOn), in: shape)
			.contentShape(shape)
		}
		.buttonStyle(.plain)
		.accessibilityLabel(kind.title)
		.accessibilityAddTraits(isOn ? .isSelected : [])
		.help(isLast ? "\(kind.title). At least one key stays on." : kind.title)
	}
}

private struct HapticSlider: View {
	private static let range = Config.hapticRange

	let title: String
	let ends: (low: String, high: String)
	/// What VoiceOver says for each stop.
	let names: [String]
	@Binding var value: Int

	var body: some View {
		Slider(value: position, in: Double(Self.range.lowerBound)...Double(Self.range.upperBound), step: 1) {
			Text(title)
		} minimumValueLabel: {
			Text(ends.low).foregroundStyle(.secondary)
		} maximumValueLabel: {
			Text(ends.high).foregroundStyle(.secondary)
		}
		.accessibilityValue(names[value - Self.range.lowerBound])
	}

	private var position: Binding<Double> { Binding { Double(value) } set: { value = Int($0.rounded()) } }
}
