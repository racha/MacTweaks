extension Templates {
	static let everyday = [
		general("Media", [
			button("Previous", "backward.fill", .previousTrack),
			button("Play/Pause", "playpause.fill", .playPause, weight: 1.5),
			button("Next", "forward.fill", .nextTrack),
		], left: .brightness, right: .volume, bottom: .trackPosition, shapes: [shape("Swipe down", .mute)]),

		general("Everyday", [
			button("Copy", "doc.on.doc", .copy),
			button("Paste", "doc.on.clipboard", .paste),
			button("Undo", "arrow.uturn.backward", .undo),
			button("Screenshot", "camera.viewfinder", .screenshotSelection),
			button("Spotlight", "magnifyingglass", .spotlight),
			button("Play/Pause", "playpause.fill", .playPause),
		], left: .brightness, right: .volume, shapes: [shape("Circle", .missionControl), shape("Tick", .lastApp)]),

		general("Windows and Spaces", [
			button("All windows", "rectangle.3.group", .missionControl),
			button("App windows", "macwindow.on.rectangle", .appWindows),
			button("Desktop", "menubar.dock.rectangle", .showDesktop),
			button("Last app", "arrow.left.arrow.right", .lastApp),
			button("Full screen", "arrow.up.left.and.arrow.down.right", .fullScreen),
			button("Minimize", "minus.rectangle", .minimize),
		], left: .switchApps, right: .switchTabs, bottom: .switchDesktops, shapes: [shape("Swipe up", .missionControl), shape("Swipe down", .showDesktop)]),

		general("Browsing", [
			button("Back", "chevron.left", .back),
			button("Forward", "chevron.right", .forward),
			button("Reload", "arrow.clockwise", .reload),
			button("New tab", "plus.square", .newTab),
			button("Close tab", "xmark.square", .closeTab),
		], left: .zoom, right: .scroll, bottom: .switchTabs, shapes: [shape("Swipe left", .back), shape("Swipe right", .forward)]),

		general("Writing", [
			button("Cut", "scissors", .cut),
			button("Copy", "doc.on.doc", .copy),
			button("Paste", "doc.on.clipboard", .paste),
			button("Select all", "selection.pin.in.out", .selectAll),
			button("Bold", "bold", press(.b, .command)),
			button("Italic", "italic", press(.i, .command)),
		], left: .undoRedo, right: .scroll, bottom: .custom(up: press(.right, .option), down: press(.left, .option)), shapes: [shape("Z", .undo)]),

		general("Reading", [
			button("Page up", "arrow.up.doc", press(.pageUp)),
			button("Page down", "arrow.down.doc", press(.pageDown), weight: 2),
		], left: .brightness, right: .scroll, bottom: .zoom, shapes: [shape("Circle", .fullScreen)]),

		general("Screenshots", [
			button("Screen", "macwindow", .screenshotScreen),
			button("Selection", "rectangle.dashed", .screenshotSelection, weight: 1.5),
			button("Options", "camera.badge.ellipsis", .screenshotToolbar),
		], left: .zoom, right: .scroll, shapes: [shape("Circle", .screenshotSelection), shape("Triangle", .screenshotToolbar)]),

		general("Presenter", [
			button("Previous", "arrow.left", press(.left)),
			button("Next", "arrow.right", press(.right), weight: 2),
		], left: .brightness, right: .volume, shapes: [shape("Swipe left", press(.right)), shape("Swipe right", press(.left))]),

		general("Video", [
			button("Skip back", "gobackward", press(.left)),
			button("Play/Pause", "playpause.fill", .playPause, weight: 2),
			button("Skip ahead", "goforward", press(.right)),
		], left: .brightness, right: .volume, shapes: [shape("Circle", .fullScreen)]),

		general("Mac Controls", [
			button("Dimmer", "sun.min", .brightnessDown),
			button("Brighter", "sun.max", .brightnessUp),
			button("Mute", "speaker.slash.fill", .mute),
			button("Display off", "display", .sleepDisplay),
			button("Lock", "lock.fill", .lockScreen),
		], left: .brightness, right: .volume, bottom: .keyboardBrightness),

		general("Minimal", [button("Play/Pause", "playpause.fill", .playPause)], right: .volume, drawEnabled: false),
	]
}
