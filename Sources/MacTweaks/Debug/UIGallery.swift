import AppKit
import MacTweaksCore
import SwiftUI

/// `MacTweaks --ui-gallery <output folder>`: draws every HUD state and settings pane with sample data to PNG files, then exits.
/// Uses a temporary config file, never the real one.
@MainActor
enum UIGallery {
	private static let settleTime = Duration.seconds(0.4)
	private static let panelMargin = 24.0

	static func run(outputPath: String?) -> Never {
		guard let outputPath else {
			print("Usage: MacTweaks --ui-gallery <output folder>")
			exit(64)
		}

		NSApplication.shared.setActivationPolicy(.accessory)
		Task {
			do {
				try await render(to: URL(filePath: outputPath, directoryHint: .isDirectory))
				try await check()
				print("All checks passed")
				exit(0)
			} catch {
				print("Gallery failed: \(error)")
				exit(1)
			}
		}
		NSApplication.shared.run()
		exit(0)
	}

	private static func render(to folder: URL) async throws {
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		for (scheme, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
			for (name, view) in hudStates + panes {
				let url = folder.appending(path: "\(name)-\(scheme).png")
				try await png(of: view, appearance: appearance).write(to: url)
				print(url.path)
			}
			for style in AppStyle.allCases {
				func url(_ name: String) -> URL { folder.appending(path: "\(name)-\(style.rawValue)-\(scheme).png") }

				for (name, view) in settingsWindows(style) {
					try await photograph(settingsWindow(view), appearance: appearance, to: url(name))
					guard name.hasSuffix("-8") || name.hasSuffix("-permission") else { continue }

					try await photograph(settingsWindow(view, size: SettingsView.minimumSize), appearance: appearance, to: url("\(name)-small"))
				}
				for (name, view) in panels { try await photograph(panelWindow(view, style: style), appearance: appearance, to: url(name)) }
			}
		}
	}

	private static func settingsWindow(_ view: SettingsView, size: CGSize = SettingsView.defaultSize) -> NSWindow {
		let window = SettingsWindowController.makeWindow(showing: view)
		window.setContentSize(size)
		return window
	}

	/// The background of the real indicator and card, above a busy picture in the same window.
	private static func panelWindow(_ view: AnyView, style: AppStyle) -> NSWindow {
		let hosting = NSHostingView(rootView: view)
		let size = hosting.fittingSize
		let frame = CGRect(origin: .zero, size: size).insetBy(dx: -panelMargin, dy: -panelMargin)
		let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
		window.isReleasedWhenClosed = false
		let root = NSView(frame: CGRect(origin: .zero, size: frame.size))
		window.contentView = root

		let picture = NSHostingView(rootView: wallpaper.overlay { Text(String(repeating: "Busy background ", count: 60)).font(.title.bold()).foregroundStyle(.white) })
		picture.frame = root.bounds
		root.addSubview(picture)

		let surface = PanelSurface(frame: root.bounds.insetBy(dx: panelMargin, dy: panelMargin))
		surface.apply(style)
		hosting.frame = CGRect(origin: .zero, size: size)
		surface.content.addSubview(hosting)
		root.addSubview(surface)
		return window
	}

	/// Through the window server, because a bitmap of the views leaves out blur and the title bar.
	private static func photograph(_ window: NSWindow, appearance: NSAppearance.Name, to url: URL) async throws {
		window.appearance = NSAppearance(named: appearance)
		window.orderFrontRegardless()
		defer { window.close() }
		try await Task.sleep(for: settleTime)

		let capture = try Process.run(URL(filePath: "/usr/sbin/screencapture"), arguments: ["-x", "-o", "-l", String(window.windowNumber), url.path])
		capture.waitUntilExit()
		guard capture.terminationStatus == 0 else { throw GalleryError.noPhoto }
		print(url.path)
	}

	private static func png(of view: AnyView, appearance: NSAppearance.Name) async throws -> Data {
		let hosting = NSHostingView(rootView: view)
		let window = NSWindow(contentRect: CGRect(origin: .zero, size: hosting.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
		window.isReleasedWhenClosed = false
		window.appearance = NSAppearance(named: appearance)
		window.contentView = hosting
		window.setContentSize(hosting.fittingSize)
		defer { window.close() }
		try await Task.sleep(for: settleTime)

		hosting.layoutSubtreeIfNeeded()
		guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { throw GalleryError.noBitmap }

		hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
		guard let data = bitmap.representation(using: .png, properties: [:]) else { throw GalleryError.noBitmap }
		return data
	}

	// MARK: Samples

	private static let zigzag = [(0.45, 0.65), (0.85, 0.66), (0.5, 0.35), (0.9, 0.34)].map { CGPoint(x: $0.0, y: $0.1) }
	private static let match = StrokeResult.matched(shape: "Circle", action: .missionControl)

	private static let wide: Layout = {
		var layout = Layout.everything
		layout.name = "Eight buttons"
		layout.bundleID = "com.apple.Safari"
		layout.bottom = .scroll
		layout.left = .custom(up: .shortcut(KeyCombo(keyCode: 24, modifiers: [.command])), down: .openLink(url: "https://example.com"))
		let actions: [PadAction] = [.back, .forward, .reload, .newTab, .closeTab, .previousTab, .nextTab, .shortcut(KeyCombo(keyCode: 37, modifiers: [.command]))]
		layout.buttons = actions.map { PadButton(title: ActionCatalog.info($0).title, symbol: ActionCatalog.info($0).symbol, action: $0) }
		layout.buttons[7].title = "Address bar"
		layout.shapes.append(Shape(name: "Zigzag", action: .lockScreen, samples: [zigzag, zigzag, zigzag]))
		return layout
	}()

	private static let partsOff = Layout(name: "Notes", bundleID: "com.apple.Notes", buttonsEnabled: false, buttons: [PadButton(title: "One")], drawEnabled: false)

	private static func makeModel() -> AppModel {
		let url = FileManager.default.temporaryDirectory.appending(path: "MacTweaksGallery-\(UUID().uuidString)/config.json")
		let model = AppModel(store: ConfigStore(url: url))
		model.config.layouts += [wide, partsOff]
		model.accessibilityGranted = true
		model.trackpadFound = true
		model.multitouchAvailable = true
		return model
	}

	// MARK: Views

	private static var hudStates: [(String, AnyView)] {
		let everything = Layout.everything
		var untitled = wide
		untitled.buttons[7].title = ""
		var weighted = everything
		weighted.buttons[1].weight = 2
		let sliding = PadState(held: true, finger: CGPoint(x: 0.94, y: 0.5), zone: .slider(.right), sliderLevel: 0.62)
		let drawing = PadState(held: true, finger: CGPoint(x: 0.5625, y: 0.34), zone: .draw, stroke: zigzag)
		let tapping = PadState(held: true, finger: CGPoint(x: 0.5, y: 0.9), zone: .button(1), pressedButton: 1)
		let states: [(String, HUDContent)] = [
			("volume", .slider(.volume, edge: .right, level: 0.62, steps: 0)),
			("volume-full", .slider(.volume, edge: .right, level: 1, steps: 0)),
			("stepped", .slider(.switchApps, edge: .left, level: nil, steps: 2)),
			("stepped-bottom", .slider(.keyboardBrightness, edge: .bottom, level: nil, steps: -1)),
			("buttons-3", .buttons(weighted, active: 1, isLit: true)),
			("buttons-8", .buttons(wide, active: 7, isLit: true)),
			("buttons-untitled", .buttons(untitled, active: 7, isLit: true)),
			("buttons-slid-off", .buttons(everything, active: 1, isLit: false)),
			("stroke", .stroke(zigzag, aspect: PadMetrics.aspect)),
			("match", .result(match)),
			("no-match", .result(.noMatch)),
			("pad-slider", .wholePad(everything, sliding)),
			("pad-button", .wholePad(everything, tapping)),
			("pad-stroke", .wholePad(wide, drawing)),
			("pad-match", .wholePad(wide, PadState(held: true, result: match))),
		]
		return states.map { ("hud-\($0)", AnyView(onWallpaper(HUDView(content: $1)))) } + [
			("access-card", AnyView(onWallpaper(AccessCard(isAboveWindow: false)))),
			("access-card-above", AnyView(onWallpaper(AccessCard(isAboveWindow: true)))),
			("bar-tiles", AnyView(barTiles(dockSize: 62))),
			("bar-tiles-small", AnyView(barTiles(dockSize: 44))),
			("bar-cards", AnyView(barCards)),
		]
	}

	private static var panels: [(String, AnyView)] {
		let touching = PadState(held: true, finger: CGPoint(x: 0.5, y: 0.9), zone: .button(1), pressedButton: 1)
		return [
			("panel-volume", AnyView(HUDView(content: .slider(.volume, edge: .right, level: 0.62, steps: 0)))),
			("panel-buttons", AnyView(HUDView(content: .buttons(wide, active: 7, isLit: true)))),
			("panel-pad", AnyView(HUDView(content: .wholePad(.everything, touching)))),
			("panel-pad-off", AnyView(HUDView(content: .wholePad(partsOff, PadState(held: true))))),
			("panel-access-card", AnyView(AccessCard(isAboveWindow: false))),
		]
	}

	private static func makeNote(_ text: String) -> BarWidget {
		let folder = makeModel().supportFolder
		try? NoteStore(folder: folder).save(text)
		return NoteWidget(folder: folder)
	}

	private static let songStart = Date.now

	private static func makePlayer(isPlaying: Bool, cover: Color?) -> BarWidget {
		let song = Song(title: "A song with a longer name", artist: "Some Band", isPlaying: isPlaying, duration: 214, position: .init(83, at: songStart))
		let picture = cover.map { ImageRenderer(content: LinearGradient(colors: [$0, .black], startPoint: .top, endPoint: .bottom).frame(width: 200, height: 200)).cgImage } ?? nil
		return NowPlayingWidget(sample: song, cover: picture)
	}

	/// Every widget at the size of its place in the Dock, then hovered and pressed ones.
	private static func barTiles(dockSize: Double) -> some View {
		let rest = CGSize(width: dockSize + 4, height: dockSize + 20)
		let geometry = DockGeometry(tileFrames: [], separator: .zero, display: .zero, restWidth: rest.width, magnifiedSize: nil)
		let widgets = WidgetKind.allCases.map { BarWidgets.type(of: $0).init(folder: makeModel().supportFolder) }
		let (normal, hovered, pressed, hoveredButton, pressedButton) = (TileLook(), TileLook(), TileLook(), TileLook(), TileLook())
		hovered.isHovered = true
		pressed.isPressed = true
		(hoveredButton.isHovered, hoveredButton.hoveredControl) = (true, "next")
		(pressedButton.isHovered, pressedButton.pressedControl) = (true, "play")
		func tile(_ widget: BarWidget, _ look: TileLook) -> some View {
			let (tiles, slot) = (widget.kind.tiles, CGSize(width: rest.width * Double(widget.kind.tiles), height: rest.height))
			let size = geometry.place(in: CGRect(origin: .zero, size: slot), tiles: tiles, scale: 2, isStill: true)?.size ?? .zero
			return TileFrame(look: look, content: widget.tile).frame(width: size.width, height: size.height).frame(width: slot.width, height: slot.height)
		}
		return VStack(spacing: 0) {
			HStack(spacing: 0) {
				ForEach(widgets.map(\.kind), id: \.self) { kind in tile(widgets.first { $0.kind == kind }!, normal) }

				tile(makeNote("Milk and bread"), normal)
			}

			HStack(spacing: 0) {
				tile(makePlayer(isPlaying: true, cover: .orange), normal)
				tile(makePlayer(isPlaying: true, cover: .blue), hoveredButton)
				tile(makePlayer(isPlaying: false, cover: .gray), pressedButton)
				tile(makePlayer(isPlaying: false, cover: nil), hovered)
				tile(widgets[2], pressed)
			}
		}
		.padding(24)
		.background(wallpaper)
	}

	private static var barCards: some View {
		let cards = [makePlayer(isPlaying: true, cover: .orange), makePlayer(isPlaying: false, cover: .gray), NowPlayingWidget(folder: makeModel().supportFolder), makeNote("Milk and bread\nCall Ana"), makeNote("")]
		return HStack(alignment: .bottom, spacing: 24) {
			ForEach(cards.indices, id: \.self) { cards[$0].card.fixedSize().darkSurface(cornerRadius: 20) }
		}
		.padding(24)
		.background(wallpaper)
	}

	private static var wallpaper: some View { LinearGradient(colors: [.teal, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing) }

	/// Bitmaps can't show the blur, so a plain window colour stands in for either style here. `panels` has the real backgrounds.
	private static func onWallpaper(_ view: some View) -> some View {
		view
			.background(Color(nsColor: .windowBackgroundColor).opacity(0.85), in: .rect(cornerRadius: 16))
			.padding(24)
			.background(wallpaper)
	}

	private static func settingsWindows(_ style: AppStyle) -> [(String, SettingsView)] {
		let model = makeModel()
		let layouts = model.config.layouts
		let (everything, eight, off) = (SettingsPage.layout(layouts[0].id), SettingsPage.layout(layouts[1].id), SettingsPage.layout(layouts[2].id))

		let twoKeys = makeModel()
		twoKeys.config.activationKey = ActivationKey(keys: [ModifierKey(kind: .control), ModifierKey(kind: .option, side: .left)])
		let troubled = makeModel()
		troubled.accessibilityGranted = false
		troubled.config.activationKey = ActivationKey(keys: [ModifierKey(kind: .fn)])
		let disabled = makeModel()
		disabled.config.enabled = false
		disabled.config.indicatorMode = .none
		let noShapes = makeModel()
		noShapes.config.layouts[0].shapes = []
		let bar = makeModel()
		bar.config.bar = BarConfig(enabled: true, widgets: [.nowPlaying, .timer, .battery, .activity, .sound, .note])
		bar.barStatus.hasBackup = true
		let barTrouble = makeModel()
		barTrouble.config.bar.enabled = true
		barTrouble.barStatus.found = DockLayout.find(in: DockLayout.reserve(3, in: []))
		barTrouble.barStatus.problem = .tilesChanged
		for model in [model, twoKeys, troubled, disabled, noShapes, bar, barTrouble] { model.config.style = style }

		return [
			("settings-general", SettingsView(model: model)),
			("settings-pad", SettingsView(model: model, page: .pad)),
			("settings-pad-two-keys", SettingsView(model: twoKeys, page: .pad)),
			("settings-pad-no-permission", SettingsView(model: troubled, page: .pad)),
			("settings-pad-off", SettingsView(model: disabled, page: .pad)),
			("settings-buttons", SettingsView(model: model, page: everything)),
			("settings-buttons-8", SettingsView(model: model, page: eight)),
			("settings-slider", SettingsView(model: model, page: everything, part: .right)),
			("settings-slider-custom", SettingsView(model: model, page: eight, part: .left)),
			("settings-shapes", SettingsView(model: model, page: eight, part: .draw)),
			("settings-shapes-empty", SettingsView(model: noShapes, page: .layout(noShapes.config.layouts[0].id), part: .draw)),
			("settings-parts-off", SettingsView(model: model, page: off, part: .bottom)),
			("settings-buttons-off", SettingsView(model: model, page: off)),
			("settings-bar-first", SettingsView(model: model, page: .bar)),
			("settings-bar-full", SettingsView(model: bar, page: .bar)),
			("settings-bar-trouble", SettingsView(model: barTrouble, page: .bar)),
			("settings-bar-no-permission", SettingsView(model: troubled, page: .bar)),
		]
	}

	private static var panes: [(String, AnyView)] {
		let model = makeModel()
		let troubled = makeModel()
		troubled.accessibilityGranted = false
		let layouts = model.config.layouts
		let shapes = layouts[0].shapes

		let views = [
			("templates-app", AnyView(TemplateSheet(model: model, target: layouts[0], open: { _ in }, selection: "app.final-cut-pro"))),
			("templates-everyday", AnyView(TemplateSheet(model: model, target: layouts[1], open: { _ in }, selection: "everyday.windows-and-spaces"))),
			("templates-empty", AnyView(TemplateSheet(model: model, target: layouts[0], templates: [], open: { _ in }))),
			("templates-all", AnyView(allTemplates)),
			("teach-conflict", AnyView(TeachShapeSheet(model: model, shapes: BuiltInShapes.all, save: { _ in }, samples: [zigzag, zigzag, zigzag], name: "Zigzag"))),
			("teach", AnyView(TeachShapeSheet(model: model, shapes: shapes, save: { _ in }))),
			("teach-ready", AnyView(TeachShapeSheet(model: model, shapes: shapes, save: { _ in }, samples: [zigzag, zigzag, zigzag], name: "Zigzag"))),
			("teach-no-permission", AnyView(TeachShapeSheet(model: troubled, shapes: shapes, save: { _ in }))),
			("action-picker", AnyView(actionPickers)),
		]
		// The window paints this itself on screen, but not into the bitmap.
		return views.map { ($0, AnyView($1.background(Color(nsColor: .windowBackgroundColor)))) }
	}

	/// Every template at the size of the whole-pad HUD, to spot titles that don't fit.
	private static var allTemplates: some View {
		LazyVGrid(columns: Array(repeating: GridItem(.fixed(440), spacing: 16), count: 6), spacing: 16) {
			ForEach(Templates.all) { template in
				VStack(spacing: 4) {
					Text(template.name).font(.headline)
					PadDiagram(layout: template.layout)
				}
			}
		}
		.padding(16)
	}

	private static var actionPickers: some View {
		let actions: [PadAction] = [
			.playPause, .openApp(bundleID: "com.apple.Safari"), .openFile(path: "/etc/hosts"), .openFolder(path: "/Applications"), .openLink(url: "https://example.com"),
			.shortcut(KeyCombo(keyCode: 40, modifiers: [.command, .shift])), .typeText("Kind regards"), .runShortcut(name: "Start Focus"),
		]
		return Form {
			ForEach(actions, id: \.self) { action in Section { ActionPicker(title: "Action", action: .constant(action)) } }

			Section { ActionPicker(title: "Not finished yet", action: .constant(.none), unfinished: .shortcut(ActionCatalog.unsetCombo)) }
		}
		.formStyle(.grouped)
		.environment(\.loadShortcuts) { ["Start Focus", "Log Water"] }
		.frame(width: 480, height: 780)
	}

	// MARK: Checks

	private static func check() async throws {
		checkPlacement()
		checkAccessPlacement()
		checkAccessPayload()
		checkCatalog()
		checkTemplates()
		try await checkHUDTiming()
		try await checkTeachCapture()
		try await checkRecorder()
		try await checkWindowButtons()
	}

	/// The window, its buttons and the title bar must not move between pages or styles. The sidebar's own list switches pages, as a click does.
	private static func checkWindowButtons() async throws {
		let model = makeModel()
		let window = SettingsWindowController.makeWindow(showing: SettingsView(model: model))
		window.orderFrontRegardless()
		defer { window.close() }
		try await Task.sleep(for: settleTime)
		func places() -> [CGRect] {
			let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap(window.standardWindowButton)
			return buttons.map { $0.convert($0.bounds, to: nil) } + [window.contentLayoutRect, window.frame]
		}
		let general = places()
		func expectNoMove(_ change: String) async throws {
			for _ in 0..<20 {
				try await Task.sleep(for: .milliseconds(20))
				precondition(places() == general, "\(change) moved the window buttons: \(general) to \(places())")
			}
		}
		for style in [AppStyle.transparent, .flat, .transparent, .flat] {
			let title = window.title
			model.config.style = style
			try await expectNoMove(style.title)
			precondition(window.title == title, "\(style.title) went from \(title) to \(window.title)")
			guard let list = window.contentView.flatMap(sidebarList) else { preconditionFailure("No sidebar list") }

			// Rows 1 and 6 are the section titles.
			for (row, title) in [(2, "Pad"), (3, "Everything"), (7, "Bar"), (4, "Eight buttons"), (0, "General"), (5, "Notes")] {
				list.selectRowIndexes([row], byExtendingSelection: false)
				try await expectNoMove(title)
				precondition(window.title == title, "Row \(row) opened \(window.title)")
			}
		}
		print("Window buttons: \(general)")
	}

	private static func sidebarList(in view: NSView) -> NSOutlineView? { view as? NSOutlineView ?? view.subviews.lazy.compactMap(sidebarList).first }

	private static func checkPlacement() {
		let area = CGRect(x: 0, y: 50, width: 1000, height: 700)
		let size = CGSize(width: 200, height: 60)
		func origin(_ placement: IndicatorPlacement, _ x: Double, _ y: Double) -> CGPoint {
			HUDPlacement.origin(for: size, placement: placement, pointer: CGPoint(x: x, y: y), in: area)
		}
		precondition(origin(.bottomOfScreen, 0, 0) == CGPoint(x: 400, y: 130))
		precondition(origin(.besidePointer, 500, 400) == CGPoint(x: 524, y: 316))
		precondition(origin(.besidePointer, 990, 55) == CGPoint(x: 800, y: 50))
	}

	/// Windows count from the top left of the first screen, results from its bottom left.
	private static func checkAccessPlacement() {
		let main = (frame: CGRect(x: 0, y: 0, width: 1000, height: 800), visible: CGRect(x: 0, y: 50, width: 1000, height: 720))
		let upper = (frame: CGRect(x: -200, y: 800, width: 1400, height: 900), visible: CGRect(x: -200, y: 800, width: 1400, height: 870))
		let left = (frame: CGRect(x: -900, y: 100, width: 900, height: 700), visible: CGRect(x: -900, y: 100, width: 900, height: 670))
		func check(_ window: CGRect, _ x: Double, _ y: Double, isAboveWindow: Bool = false) {
			let place = AccessPlacement.place(CGSize(width: 400, height: 100), beside: window, screens: [main, upper, left])
			precondition(place?.origin == CGPoint(x: x, y: y) && place?.isAboveWindow == isAboveWindow, "\(window) gave \(String(describing: place))")
		}
		check(CGRect(x: 200, y: 100, width: 600, height: 400), 300, 188)
		check(CGRect(x: 200, y: 300, width: 600, height: 400), 300, 512, isAboveWindow: true)
		check(CGRect(x: 200, y: 40, width: 600, height: 700), 300, 50)
		check(CGRect(x: 800, y: 100, width: 600, height: 400), 600, 188)
		check(CGRect(x: 0, y: -800, width: 600, height: 400), 100, 1088)
		check(CGRect(x: 0, y: -500, width: 600, height: 450), 100, 1312, isAboveWindow: true)
		check(CGRect(x: -850, y: 100, width: 600, height: 400), -750, 188)
	}

	private static func checkAccessPayload() {
		let pasteboard = NSPasteboard.withUniqueName()
		defer { pasteboard.releaseGlobally() }
		pasteboard.writeObjects([AppIconDragView.payload])
		let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
		precondition(urls?.map(\.standardizedFileURL) == [Bundle.main.bundleURL.standardizedFileURL])
		print("Drag payload: \(urls ?? [])")
	}

	private static func checkCatalog() {
		let infos = ActionCatalog.actions.map(ActionCatalog.info)
		precondition(Set(infos.map(\.title)).count == infos.count)
		let symbols = infos.map(\.symbol) + ActionCatalog.sliderActions.map(ActionCatalog.symbol) + WidgetKind.allCases.map(\.symbol) + ["dock.rectangle"]
		for symbol in symbols { precondition(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "No symbol \(symbol)") }
	}

	/// The templates are shared values, so applying one twice must not repeat any id.
	private static func checkTemplates() {
		for template in Templates.all {
			var (first, second) = (Layout(), Layout())
			first.copyParts(from: template.layout)
			second.copyParts(from: template.layout)
			let ids = [template.layout, first, second].flatMap { [$0.id] + $0.buttons.map(\.id) + $0.shapes.map(\.id) }
			precondition(Set(ids).count == ids.count, "\(template.name) repeats an id")
			for button in first.buttons { precondition(NSImage(systemSymbolName: button.symbol, accessibilityDescription: nil) != nil, "No symbol \(button.symbol)") }
		}
	}

	/// Shows the real panel for about five seconds.
	private static func checkHUDTiming() async throws {
		let model = makeModel()
		let hud = HUDController(model: model)
		let layout = model.config.layouts[0]
		let held = PadState(held: true)
		let touching = PadState(held: true, finger: CGPoint(x: 0.94, y: 0.5), zone: .slider(.right), sliderLevel: 0.5)
		let matched = PadState(held: true, result: match)

		hud.update(held, layout: layout)
		precondition(!hud.isShown)
		hud.update(touching, layout: layout)
		precondition(hud.isShown)
		hud.update(PadState(), layout: layout)
		precondition(!hud.isShown)

		// A lift lingers for 0.4 s, unless the key goes up.
		hud.update(touching, layout: layout)
		hud.update(held, layout: layout)
		try await Task.sleep(for: .seconds(0.25))
		precondition(hud.isShown)
		try await Task.sleep(for: .seconds(0.3))
		precondition(!hud.isShown)
		hud.update(touching, layout: layout)
		hud.update(held, layout: layout)
		hud.update(PadState(), layout: layout)
		precondition(!hud.isShown)

		// A new touch takes over, so the earlier lift's timer must not hide it.
		hud.update(touching, layout: layout)
		hud.update(held, layout: layout)
		hud.update(touching, layout: layout)
		try await Task.sleep(for: .seconds(0.6))
		precondition(hud.isShown)
		hud.update(PadState(), layout: layout)

		hud.update(matched, layout: layout)
		hud.update(PadState(), layout: layout)
		try await Task.sleep(for: .seconds(0.6))
		precondition(hud.isShown)
		try await Task.sleep(for: .seconds(0.4))
		precondition(!hud.isShown)

		model.config.indicatorMode = .wholePad
		hud.update(held, layout: layout)
		precondition(!hud.isShown)
		try await Task.sleep(for: .seconds(0.4))
		precondition(hud.isShown)
		hud.hide()
		precondition(!hud.isShown)

		model.config.indicatorMode = .none
		hud.update(touching, layout: layout)
		hud.update(matched, layout: layout)
		precondition(!hud.isShown)
	}

	private static func checkTeachCapture() async throws {
		let model = makeModel()
		let window = NSWindow(contentViewController: NSHostingController(rootView: TeachShapeSheet(model: model, shapes: [], save: { _ in })))
		window.isReleasedWhenClosed = false
		window.setFrameOrigin(CGPoint(x: -20000, y: -20000))
		window.orderBack(nil)
		try await Task.sleep(for: settleTime)
		precondition(model.teachCapture != nil)
		window.contentViewController = nil
		try await Task.sleep(for: settleTime)
		precondition(model.teachCapture == nil)
		window.close()
	}

	private static func checkRecorder() async throws {
		let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 60), styleMask: .titled, backing: .buffered, defer: false)
		window.isReleasedWhenClosed = false
		let recorder = KeyRecorderButton()
		var recorded: [KeyCombo] = []
		recorder.onRecord = { recorded.append($0) }
		window.contentView?.addSubview(recorder)

		func press(_ keyCode: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags = []) async throws {
			recorder.performClick(nil)
			let event = NSEvent.keyEvent(
				with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil,
				characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode
			)
			if let event { NSApp.postEvent(event, atStart: false) }
			try await Task.sleep(for: .seconds(0.1))
		}
		try await press(12, "q", .command)
		try await press(13, "w", .command)
		try await press(53, "\u{1b}")
		try await press(123, "\u{F702}", [.function, .shift])
		precondition(recorded == [
			KeyCombo(keyCode: 12, modifiers: [.command]), KeyCombo(keyCode: 13, modifiers: [.command]), KeyCombo(keyCode: 123, modifiers: [.shift]),
		])
		window.close()
	}
}

private enum GalleryError: Error { case noBitmap, noPhoto }
