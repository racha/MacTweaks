import MacTweaksCore
import SwiftUI

/// The parts of MacTweaks, in the order of the sidebar.
enum SettingsPage: String, CaseIterable {
	case pad = "Pad", bar = "Bar", general = "General"

	fileprivate var symbol: String {
		switch self {
		case .pad: "hand.draw"
		case .bar: "dock.rectangle"
		case .general: "slider.horizontal.3"
		}
	}

	fileprivate var tint: Color {
		switch self {
		case .pad: SettingsColors.accent
		case .bar: Color(hex: 0xC2500FFF)
		case .general: Color(hex: 0x5C5F6BFF)
		}
	}
}

struct SettingsView: View {
	nonisolated static let defaultSize = CGSize(width: 980, height: 600)
	nonisolated static let minimumSize = CGSize(width: 860, height: 560)
	private static let sidebarWidth = 172.0
	/// The window's title bar floats above the sidebar and the top row of a page, which is as high as it.
	static let topRowHeight = 52.0

	@Bindable var model: AppModel
	@State var page = SettingsPage.pad
	/// Here, so Pad looks the same after a visit to another page.
	@State var padSelection = PadSelection()

	var body: some View {
		HStack(spacing: 0) {
			SettingsSidebar(page: $page, problems: SettingsPage.allCases.filter(hasProblem)).frame(width: Self.sidebarWidth)

			content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
		}
		.frame(minWidth: Self.minimumSize.width, minHeight: Self.minimumSize.height)
		.background { SettingsBackground() }
		.font(.system(size: 13))
		.environment(\.appStyle, model.config.style)
		.settingsTheme(model.config.style)
		.onChange(of: model.requestedPage, initial: true) {
			guard let requested = model.requestedPage else { return }

			page = requested
			model.requestedPage = nil
		}
		.onChange(of: model.requestedLayout, initial: true) {
			guard let requested = model.requestedLayout else { return }

			padSelection.layoutID = requested
			model.requestedLayout = nil
		}
	}

	@ViewBuilder
	private var content: some View {
		switch page {
		case .pad: PadPane(model: model, selection: $padSelection)
		case .bar: BarPane(model: model)
		case .general: GeneralPane(model: model)
		}
	}

	private func hasProblem(_ page: SettingsPage) -> Bool {
		switch page {
		case .pad: MenuBarController.padProblem(in: model) != nil
		case .bar: MenuBarController.barProblem(in: model) != nil
		case .general: model.saveError != nil
		}
	}
}

private struct SettingsBackground: View {
	@Environment(\.appStyle) private var style
	@Environment(\.settingsColors) private var colors

	var body: some View {
		ZStack {
			if style == .transparent { WindowBlur() }
			colors.window
		}
	}
}

/// SwiftUI's own materials only blur what is inside the window.
private struct WindowBlur: NSViewRepresentable {
	func makeNSView(context: Context) -> NSVisualEffectView {
		let view = NSVisualEffectView()
		view.material = .underWindowBackground
		view.blendingMode = .behindWindow
		view.state = .active
		return view
	}

	func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

private struct SettingsSidebar: View {
	@Binding var page: SettingsPage
	let problems: [SettingsPage]

	@Environment(\.settingsColors) private var colors

	var body: some View {
		VStack(spacing: 4) {
			// The title is not a button, so it moves the window like the empty space around it.
			SidebarTitle().allowsHitTesting(false).frame(height: 104, alignment: .bottom).background { WindowDragArea() }

			ForEach(SettingsPage.allCases, id: \.self) { item in
				Button { page = item } label: { SidebarRow(page: item, isChosen: item == page, hasProblem: problems.contains(item)) }
					.buttonStyle(RowStyle(radius: 9, fill: item == page ? colors.chosenRow : .clear))
					.accessibilityAddTraits(item == page ? .isSelected : [])
			}
			.padding(.horizontal, 12)

			Spacer(minLength: 0)
		}
		.background(colors.sidebar)
		.accessibilityElement(children: .contain)
		.accessibilityLabel("Parts")
	}
}

private struct SidebarTitle: View {
	var body: some View {
		HStack(spacing: 10) {
			AppIcon(side: 30)

			Text("MacTweaks").font(.system(size: 15, weight: .bold))
		}
		.frame(maxWidth: .infinity, alignment: .leading)
		.padding(.leading, 18)
		.padding(.bottom, 16)
		.accessibilityElement(children: .combine)
	}
}

/// The app's icon without the empty margin around it.
struct AppIcon: View {
	private static let margin = 0.114

	let side: Double

	var body: some View { Image(nsImage: NSApp.applicationIconImage).resizable().padding(-side * Self.margin).frame(width: side, height: side).accessibilityHidden(true) }
}

private struct SidebarRow: View {
	let page: SettingsPage
	let isChosen: Bool
	let hasProblem: Bool

	@Environment(\.settingsColors) private var colors

	var body: some View {
		HStack(spacing: 10) {
			Image(systemName: page.symbol)
				.font(.system(size: 12, weight: .semibold))
				.foregroundStyle(SettingsColors.onTint)
				.frame(width: 24, height: 24)
				.background(page.tint, in: .rect(cornerRadius: 7))
				.accessibilityHidden(true)

			Text(page.rawValue).text(13, isChosen ? .semibold : .regular)

			Spacer(minLength: 0)

			if hasProblem { Circle().fill(colors.warning).frame(width: 8, height: 8).accessibilityLabel("Needs attention") }
		}
		.padding(.horizontal, 8)
		.frame(height: 38)
	}
}

/// The row of a page in the title bar. Its empty part moves the window.
struct TopRow<Content: View>: View {
	@ViewBuilder let content: Content

	var body: some View {
		HStack(spacing: 6) { content }
			.padding(.leading, 24)
			.padding(.trailing, 20)
			.frame(maxWidth: .infinity, minHeight: SettingsView.topRowHeight, maxHeight: SettingsView.topRowHeight, alignment: .leading)
			.background { WindowDragArea() }
	}
}

struct LayoutLabel: View {
	let layout: Layout
	var title: String?

	var body: some View {
		Label {
			Text(title ?? layout.name).lineLimit(1)
		} icon: {
			LayoutIcon(bundleID: layout.bundleID)
		}
	}
}

struct LayoutIcon: View {
	private static let side = 20.0
	/// App icons have an empty margin, which would make them look smaller than the tile of Everything.
	private static let iconSide = 24.0

	let bundleID: String?

	var body: some View {
		Group {
			if let bundleID {
				Image(nsImage: AppInfo.icon(for: bundleID)).resizable().frame(width: Self.iconSide, height: Self.iconSide)
			} else {
				Image(systemName: "square.grid.2x2")
					.font(.system(size: 10, weight: .bold))
					.foregroundStyle(SettingsColors.onTint)
					.frame(width: Self.side, height: Self.side)
					.background(Color(hex: 0x5C5F6BFF), in: .rect(cornerRadius: 6))
			}
		}
		.frame(width: Self.side, height: Self.side)
		.accessibilityHidden(true)
	}
}
