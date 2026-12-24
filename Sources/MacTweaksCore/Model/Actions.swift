public struct KeyCombo: Codable, Hashable {
	public var keyCode: UInt16
	public var modifiers: [ModifierKind]

	public init(keyCode: UInt16, modifiers: [ModifierKind] = []) {
		self.keyCode = keyCode
		self.modifiers = modifiers
	}
}

public enum PadAction: Codable, Hashable {
	case none
	case playPause, nextTrack, previousTrack, volumeUp, volumeDown, mute
	case brightnessUp, brightnessDown, sleepDisplay, lockScreen
	case screenshotScreen, screenshotSelection, screenshotToolbar
	case missionControl, appWindows, showDesktop, spotlight
	case copy, paste, cut, undo, redo, selectAll
	case newTab, closeTab, nextTab, previousTab, back, forward, reload, minimize, fullScreen, lastApp
	case openApp(bundleID: String), openFile(path: String), openFolder(path: String), openLink(url: String)
	case shortcut(KeyCombo), typeText(String), runShortcut(name: String)
}

public enum SliderAction: Codable, Hashable {
	case volume, brightness, keyboardBrightness // level 0...1
	case scroll // continuous delta
	case zoom, switchApps, switchTabs, switchDesktops, undoRedo, trackPosition // stepped
	case custom(up: PadAction, down: PadAction) // stepped
}
