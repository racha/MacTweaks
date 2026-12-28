import MacTweaksCore
import ServiceManagement
import SwiftUI

struct GeneralPane: View {
	private static let columnWidth = 520.0

	@Bindable var model: AppModel

	var body: some View {
		VStack(spacing: 0) {
			if let saveError = model.saveError {
				Banner(title: "Your changes aren't saved", message: saveError) { Button("Try again") { model.saveNow() } }.padding(.top, SettingsView.topRowHeight)
			}

			VStack(spacing: 26) {
				AppHeader()

				StyleSetting(style: $model.config.style)

				LoginItemToggle(needsMoving: model.needsMoving)
			}
			.frame(width: Self.columnWidth)
			.frame(maxWidth: .infinity, maxHeight: .infinity)
		}
		.background(alignment: .top) { WindowDragArea().frame(height: SettingsView.topRowHeight) }
	}
}

private struct AppHeader: View {
	@Environment(\.settingsColors) private var colors

	var body: some View {
		VStack(spacing: 0) {
			AppIcon(side: 88)

			Text("MacTweaks").font(.system(size: 22, weight: .bold)).frame(height: 31).padding(.top, 12).accessibilityAddTraits(.isHeader)

			if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
				Text("Version \(version)").text().foregroundStyle(colors.secondary).padding(.top, 2)
			}
		}
	}
}

private struct StyleSetting: View {
	private static let styles = [AppStyle.flat, .transparent]

	@Binding var style: AppStyle

	var body: some View {
		VStack(alignment: .leading, spacing: 10) {
			Text("Style").text(14, .semibold).accessibilityAddTraits(.isHeader)

			HStack(spacing: 14) { ForEach(Self.styles, id: \.self) { choice in StyleTile(style: choice, isChosen: style == choice) { style = choice } } }
				.accessibilityElement(children: .contain)
				.accessibilityLabel("Style")
				.keyboardFocus(radius: StyleTile.cornerRadius)
				.onMoveCommand { direction in
					if direction == .left { style = Self.styles[0] }
					if direction == .right { style = Self.styles[1] }
				}
		}
	}
}

private struct StyleTile: View {
	static let cornerRadius = 19.0

	let style: AppStyle
	let isChosen: Bool
	let choose: () -> Void

	@Environment(\.settingsColors) private var colors
	@Environment(\.colorScheme) private var scheme

	var body: some View {
		let shape = RoundedRectangle(cornerRadius: Self.cornerRadius)
		Button(action: choose) {
			VStack(spacing: 9) {
				picture
					.frame(maxWidth: .infinity)
					.frame(height: 138)
					.clipShape(shape)
					.overlay { shape.strokeBorder(colors.outline) }
					.overlay { if isChosen { RoundedRectangle(cornerRadius: Self.cornerRadius + 5).strokeBorder(colors.ring, lineWidth: 2).padding(-5) } }

				Text(style.title).text(13, .semibold)
			}
			.contentShape(.rect)
		}
		.buttonStyle(LiftStyle())
		.accessibilityLabel(style.title)
		.accessibilityAddTraits(isChosen ? .isSelected : [])
	}

	/// A window above a wallpaper, with solid shapes to see through it.
	private var picture: some View {
		let look = SettingsColors.of(.flat, scheme)
		let glass = scheme == .dark ? Color(hex: 0x16171B73) : Color(hex: 0xFFFFFF80)
		let part = RoundedRectangle(cornerRadius: 6).fill(look.track)
		return Color(hex: 0x2F5D86FF)
			.overlay(alignment: .topLeading) { Circle().fill(Color(hex: 0x7A56C2FF)).frame(width: 120, height: 120).offset(x: 14, y: -26) }
			.overlay(alignment: .bottomTrailing) { Circle().fill(Color(hex: 0xD26A4CFF)).frame(width: 96, height: 96).offset(x: -16, y: 22) }
			.overlay {
				VStack(spacing: 5) {
					part.frame(height: 20)

					HStack(spacing: 5) {
						part.frame(width: 14)
						part
						part.frame(width: 14)
					}
				}
				.padding(8)
				.frame(width: 148, height: 94)
				.background(style == .flat ? look.pad : glass, in: .rect(cornerRadius: 14))
				.overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(look.line) }
			}
	}
}

private struct LoginItemToggle: View {
	/// A login item for a temporary place would point at nothing after a restart.
	let needsMoving: Bool

	@State private var status = SMAppService.mainApp.status
	@State private var error: String?

	var body: some View {
		let note = needsMoving ? "Move MacTweaks to your Applications folder first." : error
		LoginItemRow(isOn: Binding(get: { status == .enabled || status == .requiresApproval }, set: set), needsApproval: status == .requiresApproval, error: note)
			.disabled(needsMoving)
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

struct LoginItemRow: View {
	@Binding var isOn: Bool
	let needsApproval: Bool
	let error: String?

	@Environment(\.settingsColors) private var colors

	var body: some View {
		HStack(spacing: 12) {
			VStack(alignment: .leading, spacing: 0) {
				Text("Open at login").text(13, .semibold).accessibilityHidden(true)

				if let error {
					message(error, colors.warning)
				} else if needsApproval {
					message("Allow MacTweaks in System Settings, under General, Login Items.", colors.secondary)
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)

			Toggle("Open at login", isOn: $isOn).toggleStyle(SettingsSwitchStyle())
		}
		.padding(.vertical, 8)
		.padding(.horizontal, 16)
		.frame(minHeight: 54)
		.background(colors.card, in: .rect(cornerRadius: 16))
		.overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(colors.outline).allowsHitTesting(false) }
	}

	private func message(_ text: String, _ color: Color) -> some View { Text(text).text(12).foregroundStyle(color).fixedSize(horizontal: false, vertical: true) }
}
