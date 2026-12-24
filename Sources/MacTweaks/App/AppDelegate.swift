import AppKit
import Carbon
import MacTweaksCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
	// Hidden option for test runs, to leave the real settings alone.
	private let testConfigPath = CommandLine.value(after: "--config")
	private var coordinator: AppCoordinator?

	func applicationDidFinishLaunching(_ notification: Notification) {
		NSApp.setActivationPolicy(.accessory)
		let isLoginLaunch = Self.isLoginLaunch
		// Before the settings load, because HoldPad saves its last changes when it quits.
		guard Dialogs.resolveOldApp() else { return NSApp.terminate(nil) }

		let coordinator = AppCoordinator(model: testConfigPath.map { AppModel(store: ConfigStore(url: URL(filePath: $0))) } ?? AppModel())
		self.coordinator = coordinator
		coordinator.launch(atLogin: isLoginLaunch)
	}

	/// Only right while the app finishes launching, when the event that opened it is the current one.
	private static var isLoginLaunch: Bool {
		guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEOpenApplication else { return false }

		return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
	}

	/// Opening MacTweaks again from Finder or Spotlight has to show something, and the menu bar item may be out of sight.
	func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
		coordinator?.showSettings()
		return false
	}

	/// "Quit MacTweaks" in our own menus. macOS itself ends the app without this when it logs out, and the Dock must not restart then.
	@objc func quitMacTweaks(_ sender: Any?) {
		guard let coordinator else { return NSApp.terminate(sender) }

		coordinator.prepareToQuit { NSApp.terminate(nil) }
	}

	func applicationWillTerminate(_ notification: Notification) { coordinator?.quit() }
}

extension CommandLine {
	static func value(after option: String) -> String? { arguments.firstIndex(of: option).flatMap { arguments.dropFirst($0 + 1).first } }
}
