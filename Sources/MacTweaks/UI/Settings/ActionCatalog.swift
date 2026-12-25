import AppKit
import MacTweaksCore

// SwiftUI has its own Layout and Shape. In this app the plain names mean MacTweaks's.
typealias Layout = MacTweaksCore.Layout
typealias Shape = MacTweaksCore.Shape

struct ActionInfo {
	let title: String
	let symbol: String
	let group: ActionGroup
}

enum ActionGroup: String, CaseIterable {
	case basic = "None"
	case media = "Sound and media"
	case system = "Display and lock"
	case screenshots = "Screenshots"
	case windows = "Windows and Spaces"
	case editing = "Editing"
	case tabs = "Tabs and pages"
	case open = "Open"
	case keyboard = "Keyboard"

	/// Actions here are unfinished until the person fills in an app, a path, a key or some text.
	var needsDetails: Bool { self == .open || self == .keyboard }
}

/// The one place that names every action.
enum ActionCatalog {
	/// Stands in for "no key recorded yet" in the picker. Never saved.
	static let unsetCombo = KeyCombo(keyCode: .max)

	static let actions: [PadAction] = [
		.none,
		.playPause, .nextTrack, .previousTrack, .volumeUp, .volumeDown, .mute,
		.brightnessUp, .brightnessDown, .sleepDisplay, .lockScreen,
		.screenshotScreen, .screenshotSelection, .screenshotToolbar,
		.missionControl, .appWindows, .showDesktop, .spotlight, .minimize, .fullScreen, .lastApp,
		.copy, .paste, .cut, .undo, .redo, .selectAll,
		.newTab, .closeTab, .nextTab, .previousTab, .back, .forward, .reload,
		.openApp(bundleID: ""), .openFile(path: ""), .openFolder(path: ""), .openLink(url: ""), .runShortcut(name: ""),
		.shortcut(unsetCombo), .typeText(""),
	]

	static let sliderActions: [SliderAction] = [
		.volume, .brightness, .keyboardBrightness, .scroll, .zoom, .switchApps, .switchTabs, .switchDesktops, .undoRedo, .trackPosition,
		.custom(up: .none, down: .none),
	]

	static func actions(in group: ActionGroup) -> [PadAction] { actions.filter { info($0).group == group } }

	static func info(_ action: PadAction) -> ActionInfo {
		switch action {
		case .none: ActionInfo(title: "Do nothing", symbol: "circle.slash", group: .basic)
		case .playPause: ActionInfo(title: "Play or pause", symbol: "playpause.fill", group: .media)
		case .nextTrack: ActionInfo(title: "Next track", symbol: "forward.fill", group: .media)
		case .previousTrack: ActionInfo(title: "Previous track", symbol: "backward.fill", group: .media)
		case .volumeUp: ActionInfo(title: "Volume up", symbol: "speaker.wave.3.fill", group: .media)
		case .volumeDown: ActionInfo(title: "Volume down", symbol: "speaker.wave.1.fill", group: .media)
		case .mute: ActionInfo(title: "Mute", symbol: "speaker.slash.fill", group: .media)
		case .brightnessUp: ActionInfo(title: "Brightness up", symbol: "sun.max.fill", group: .system)
		case .brightnessDown: ActionInfo(title: "Brightness down", symbol: "sun.min.fill", group: .system)
		case .sleepDisplay: ActionInfo(title: "Sleep display", symbol: "moon.fill", group: .system)
		case .lockScreen: ActionInfo(title: "Lock screen", symbol: "lock.fill", group: .system)
		case .screenshotScreen: ActionInfo(title: "Capture screen", symbol: "camera.fill", group: .screenshots)
		case .screenshotSelection: ActionInfo(title: "Capture selection", symbol: "crop", group: .screenshots)
		case .screenshotToolbar: ActionInfo(title: "Screenshot toolbar", symbol: "camera.viewfinder", group: .screenshots)
		case .missionControl: ActionInfo(title: "Mission Control", symbol: "rectangle.3.group", group: .windows)
		case .appWindows: ActionInfo(title: "App windows", symbol: "macwindow.on.rectangle", group: .windows)
		case .showDesktop: ActionInfo(title: "Show desktop", symbol: "menubar.dock.rectangle", group: .windows)
		case .spotlight: ActionInfo(title: "Spotlight", symbol: "magnifyingglass", group: .windows)
		case .minimize: ActionInfo(title: "Minimize window", symbol: "minus.rectangle", group: .windows)
		case .fullScreen: ActionInfo(title: "Full screen", symbol: "arrow.up.left.and.arrow.down.right", group: .windows)
		case .lastApp: ActionInfo(title: "Last app", symbol: "arrow.left.arrow.right", group: .windows)
		case .copy: ActionInfo(title: "Copy", symbol: "doc.on.doc", group: .editing)
		case .paste: ActionInfo(title: "Paste", symbol: "doc.on.clipboard", group: .editing)
		case .cut: ActionInfo(title: "Cut", symbol: "scissors", group: .editing)
		case .undo: ActionInfo(title: "Undo", symbol: "arrow.uturn.backward", group: .editing)
		case .redo: ActionInfo(title: "Redo", symbol: "arrow.uturn.forward", group: .editing)
		case .selectAll: ActionInfo(title: "Select all", symbol: "selection.pin.in.out", group: .editing)
		case .newTab: ActionInfo(title: "New tab", symbol: "plus", group: .tabs)
		case .closeTab: ActionInfo(title: "Close tab", symbol: "xmark", group: .tabs)
		case .nextTab: ActionInfo(title: "Next tab", symbol: "arrow.right.square", group: .tabs)
		case .previousTab: ActionInfo(title: "Previous tab", symbol: "arrow.left.square", group: .tabs)
		case .back: ActionInfo(title: "Back", symbol: "chevron.left", group: .tabs)
		case .forward: ActionInfo(title: "Forward", symbol: "chevron.right", group: .tabs)
		case .reload: ActionInfo(title: "Reload", symbol: "arrow.clockwise", group: .tabs)
		case .openApp: ActionInfo(title: "Open app", symbol: "app.fill", group: .open)
		case .openFile: ActionInfo(title: "Open file", symbol: "doc.fill", group: .open)
		case .openFolder: ActionInfo(title: "Open folder", symbol: "folder.fill", group: .open)
		case .openLink: ActionInfo(title: "Open link", symbol: "link", group: .open)
		case .runShortcut: ActionInfo(title: "Run a Shortcut", symbol: "square.2.layers.3d.fill", group: .open)
		case .shortcut: ActionInfo(title: "Press keys", symbol: "keyboard", group: .keyboard)
		case .typeText: ActionInfo(title: "Type text", symbol: "text.cursor", group: .keyboard)
		}
	}

	/// The title with its details filled in, such as "Open Safari".
	static func label(_ action: PadAction) -> String {
		switch action {
		case .openApp(let bundleID) where !bundleID.isEmpty: "Open \(AppInfo.name(for: bundleID))"
		case .openFile(let path) where !path.isEmpty, .openFolder(let path) where !path.isEmpty: "Open \(FileManager.default.displayName(atPath: path))"
		case .openLink(let url) where !url.isEmpty: "Open \(URL(string: url)?.host() ?? url)"
		case .runShortcut(let name) where !name.isEmpty: "Run \(name)"
		case .shortcut(let combo): "Press \(combo.label)"
		case .typeText(let text) where !text.isEmpty: "Type “\(text)”"
		default: info(action).title
		}
	}

	static func title(_ action: SliderAction) -> String {
		switch action {
		case .volume: "Volume"
		case .brightness: "Brightness"
		case .keyboardBrightness: "Keyboard brightness"
		case .scroll: "Scroll"
		case .zoom: "Zoom"
		case .switchApps: "Switch apps"
		case .switchTabs: "Switch tabs"
		case .switchDesktops: "Switch desktops"
		case .undoRedo: "Undo and redo"
		case .trackPosition: "Track position"
		case .custom: "Custom"
		}
	}

	static func symbol(_ action: SliderAction) -> String {
		switch action {
		case .volume: "speaker.wave.2.fill"
		case .brightness: "sun.max.fill"
		case .keyboardBrightness: "light.max"
		case .scroll: "arrow.up.and.down.and.arrow.left.and.right"
		case .zoom: "plus.magnifyingglass"
		case .switchApps: "square.stack.3d.up.fill"
		case .switchTabs: "square.on.square"
		case .switchDesktops: "rectangle.split.3x1"
		case .undoRedo: "arrow.uturn.backward"
		case .trackPosition: "timeline.selection"
		case .custom: "slider.horizontal.3"
		}
	}

	static let sliderGroups = ["Levels", "Movement", "Your own"]

	static func group(_ action: SliderAction) -> String {
		switch action {
		case .volume, .brightness, .keyboardBrightness: "Levels"
		case .scroll, .zoom, .switchApps, .switchTabs, .switchDesktops, .undoRedo, .trackPosition: "Movement"
		case .custom: "Your own"
		}
	}
}

enum AppInfo {
	/// Falls back to the bundle ID, because versioned IDs such as Adobe's match no installed app exactly.
	static func name(for bundleID: String) -> String { url(for: bundleID).map(name) ?? bundleID }

	static func name(at url: URL) -> String { (FileManager.default.displayName(atPath: url.path) as NSString).deletingPathExtension }

	static func icon(for bundleID: String) -> NSImage {
		url(for: bundleID).map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSWorkspace.shared.icon(for: .applicationBundle)
	}

	private static func url(for bundleID: String) -> URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }
}

extension Layout {
	subscript(edge: PadEdge) -> SliderAction? {
		get {
			switch edge {
			case .left: left
			case .right: right
			case .bottom: bottom
			}
		}
		set {
			switch edge {
			case .left: left = newValue
			case .right: right = newValue
			case .bottom: bottom = newValue
			}
		}
	}

	/// Takes over the parts of another layout and keeps its own id, name and app.
	mutating func copyParts(from other: Layout) {
		buttonsEnabled = other.buttonsEnabled
		buttons = other.buttons.map { PadButton(title: $0.title, symbol: $0.symbol, action: $0.action, weight: $0.weight) }
		(left, right, bottom) = (other.left, other.right, other.bottom)
		drawEnabled = other.drawEnabled
		shapes = other.shapes.map { Shape(name: $0.name, action: $0.action, samples: $0.samples) }
	}
}
