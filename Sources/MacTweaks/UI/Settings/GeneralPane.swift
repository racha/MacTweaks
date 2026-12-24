import MacTweaksCore
import ServiceManagement
import SwiftUI

struct GeneralPane: View {
	@Bindable var model: AppModel

	var body: some View {
		VStack(spacing: 0) {
			AppHeader()

			form
		}
		.navigationTitle("General")
	}

	private var form: some View {
		Form {
			if let saveError = model.saveError {
				ProblemSection(title: "Your changes aren't saved", message: saveError) { Button("Try again") { model.saveNow() } }
			}

			StyleSection(style: $model.config.style)

			Section { LoginItemToggle() }
		}
		.formStyle(.grouped)
	}
}

private struct AppHeader: View {
	var body: some View {
		HStack(spacing: 14) {
			Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 60, height: 60).accessibilityHidden(true)

			HStack(alignment: .firstTextBaseline, spacing: 6) {
				Text("MacTweaks").font(.title2.weight(.semibold)).foregroundStyle(.primary)
				if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
					Text(version).font(.callout).foregroundStyle(.secondary).accessibilityLabel("Version \(version)")
				}
			}

			Spacer(minLength: 0)
		}
		.padding(.horizontal, 30)
		.padding(.top, 8)
	}
}

private struct StyleSection: View {
	private static let styles = [AppStyle.transparent, .flat]

	@Binding var style: AppStyle

	var body: some View {
		Section("Style") {
			HStack(spacing: 12) { ForEach(Self.styles, id: \.self) { choice in StyleTile(style: choice, isChosen: style == choice) { style = choice } } }
				.padding(.vertical, 2)
				.contentShape(.focusEffect, .rect(cornerRadius: StyleTile.cornerRadius))
				.accessibilityElement(children: .contain)
				// Arrow keys choose a style even when macOS doesn't let Tab reach buttons.
				.focusable(interactions: .edit)
				.onMoveCommand { direction in
					if direction == .left { style = Self.styles[0] }
					if direction == .right { style = Self.styles[1] }
				}
		}
	}
}

private struct StyleTile: View {
	static let cornerRadius = 10.0

	let style: AppStyle
	let isChosen: Bool
	let choose: () -> Void

	var body: some View {
		let shape = RoundedRectangle(cornerRadius: Self.cornerRadius)
		Button(action: choose) {
			VStack(spacing: 5) {
				ZStack {
					backdrop

					pad.padding(6).frame(width: 88, height: 54).surface(.panel, in: .rect(cornerRadius: 9)).environment(\.appStyle, style)
				}
				.frame(maxWidth: .infinity)
				.frame(height: 72)
				.clipShape(shape)
				.overlay { shape.strokeBorder(isChosen ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary), lineWidth: isChosen ? 2.5 : 1) }

				Text(style.title).font(.callout).fontWeight(isChosen ? .semibold : .regular)
			}
			.contentShape(.rect)
		}
		.buttonStyle(.plain)
		.accessibilityLabel(style.title)
		.accessibilityAddTraits(isChosen ? .isSelected : [])
	}

	/// Solid shapes, so there is something to see through the blur.
	private var backdrop: some View {
		Color.teal.opacity(0.35)
			.overlay { Circle().fill(.indigo.opacity(0.7)).frame(width: 58).offset(x: -36, y: 14) }
			.overlay { Circle().fill(.orange.opacity(0.8)).frame(width: 40).offset(x: 38, y: -14) }
	}

	private var pad: some View {
		let part = RoundedRectangle(cornerRadius: 3).fill(.primary.opacity(0.16))
		return VStack(spacing: 2) {
			HStack(spacing: 2) { ForEach(0..<3, id: \.self) { _ in part } }.frame(height: 9)

			HStack(spacing: 2) {
				part.frame(width: 9)
				part
				part.frame(width: 9)
			}
		}
	}
}

private struct LoginItemToggle: View {
	@State private var status = SMAppService.mainApp.status
	@State private var error: String?

	var body: some View {
		Toggle(isOn: Binding(get: { status == .enabled || status == .requiresApproval }, set: set)) {
			Text("Open at login")
			if let error {
				Text(error).foregroundStyle(.red)
			} else if status == .requiresApproval {
				Text("Allow MacTweaks in System Settings, under General, Login Items.")
			}
		}
		.onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in status = SMAppService.mainApp.status }
	}

	private func set(_ isOn: Bool) {
		do {
			if isOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
			error = nil
		} catch {
			self.error = "That didn't work: \(error.localizedDescription)"
		}
		status = SMAppService.mainApp.status
	}
}

struct ProblemSection<Action: View>: View {
	let title: String
	let message: String
	@ViewBuilder let action: Action

	var body: some View {
		Section {
			HStack(spacing: 12) {
				Image(systemName: "exclamationmark.triangle.fill").font(.title2).foregroundStyle(.orange).accessibilityHidden(true)

				VStack(alignment: .leading, spacing: 2) {
					Text(title).font(.headline)
					Text(message).font(.callout).foregroundStyle(.secondary)
				}

				Spacer()

				action
			}
		}
	}
}
