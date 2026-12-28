import AppKit
import MacTweaksCore

/// `MacTweaks --simulate <script.json> [--screenshots <folder>] [--dry-run]`: plays keys, touches and clicks into the real engine and HUD.
/// Runs once per indicator mode and position, with default settings, no event tap and no trackpad. Puts volume and brightness back.
@MainActor
final class Simulator {
	private static let frameInterval = 1.0 / 60
	private static let settleTime = Duration.seconds(0.2)
	private static let tolerance = 0.03
	private static let rightCommandFlags: UInt64 = 0x100010

	private let script: Script
	private let screenshots: URL?
	private let isDryRun: Bool
	private var failures = 0

	private init(script: Script, screenshots: URL?, isDryRun: Bool) {
		self.script = script
		self.screenshots = screenshots
		self.isDryRun = isDryRun
	}

	static func run() -> Never {
		guard let path = CommandLine.value(after: "--simulate"), !path.hasPrefix("--") else {
			print("Usage: MacTweaks --simulate <script.json> [--screenshots <folder>] [--dry-run]")
			exit(64)
		}

		NSApplication.shared.setActivationPolicy(.accessory)
		Task {
			do {
				let script = try JSONDecoder().decode(Script.self, from: Data(contentsOf: URL(filePath: path)))
				let folder = CommandLine.value(after: "--screenshots").map { URL(filePath: $0, directoryHint: .isDirectory) }
				if let folder { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
				let simulator = Simulator(script: script, screenshots: folder, isDryRun: CommandLine.arguments.contains("--dry-run"))
				let failures = await simulator.playAll()
				print(failures == 0 ? "Simulation passed" : "\(failures) check(s) failed")
				exit(failures == 0 ? 0 : 1)
			} catch {
				print("Simulation failed: \(error)")
				exit(1)
			}
		}
		NSApplication.shared.run()
		exit(0)
	}

	private func playAll() async -> Int {
		for mode in [IndicatorMode.indicator, .wholePad] {
			for placement in [IndicatorPlacement.bottomOfScreen, .besidePointer] {
				do { try await play(mode, placement) } catch { check(false, "\(error)") }
			}
		}
		return failures
	}

	private func play(_ mode: IndicatorMode, _ placement: IndicatorPlacement) async throws {
		print("\(mode.rawValue), \(placement.rawValue)")
		let folder = FileManager.default.temporaryDirectory.appending(path: "MacTweaksSimulator-\(UUID().uuidString)")
		let model = AppModel(store: ConfigStore(url: folder.appending(path: "config.json")))
		model.trackpadFound = true
		model.config = Config(indicatorMode: mode, indicatorPlacement: placement, layouts: [script.layout])
		var recorder: Recorder!
		let coordinator = AppCoordinator(model: model) { performer in
			recorder = Recorder(real: isDryRun ? nil : performer)
			return recorder
		}

		let (volume, wasMuted, brightness) = (Volume.level(), Volume.isMuted, Brightness.level())
		var failure: Error?
		do {
			for step in script.steps { try await perform(step, coordinator, recorder, name: "\(mode.rawValue)-\(placement.rawValue)") }
		} catch {
			failure = error
		}
		coordinator.quit()
		coordinator.hud.hide()
		// The last level write and the fade are still on their way.
		try await Task.sleep(for: Self.settleTime)
		if !isDryRun { restore(volume: volume, wasMuted: wasMuted, brightness: brightness) }
		try? FileManager.default.removeItem(at: folder)
		if let failure { throw failure }
	}

	private func restore(volume: Double?, wasMuted: Bool, brightness: Double?) {
		if let volume {
			Volume.set(volume)
			check(abs((Volume.level() ?? -1) - volume) <= Self.tolerance, "volume was not restored")
		}
		Volume.isMuted = wasMuted
		if let brightness { check(Brightness.set(brightness), "brightness was not restored") }
	}

	private func perform(_ step: Step, _ coordinator: AppCoordinator, _ recorder: Recorder, name: String) async throws {
		let engine = coordinator.engine
		switch step {
		case .key(let held): coordinator.flagsChanged(to: held ? Self.rightCommandFlags : 0)
		case .slide(let path, let seconds):
			for point in Self.frames(along: path, seconds: seconds) {
				engine.touches(Self.frame([point]))
				try await Task.sleep(for: .seconds(Self.frameInterval))
			}
		case .fingers(let points): engine.touches(Self.frame(points))
		case .lift: engine.touches(Self.frame([]))
		case .click(let expected):
			let (down, up) = (engine.mouseDown(time: Self.now), engine.mouseUp(time: Self.now))
			check("\(down)" == expected && up == down, "click was \(down), then \(up), instead of \(expected)")
		case .wait(let seconds): try await Task.sleep(for: .seconds(seconds))
		case .screenshot(let title): try saveHUD(as: "\(title)-\(name).png")
		case .expect(let hud, let frozen, let actions, let slid):
			if let hud {
				// The whole pad stays for as long as the key is down.
				let isExpected = hud || (engine.state.held && name.hasPrefix(IndicatorMode.wholePad.rawValue))
				check(coordinator.hud.isShown == isExpected, "HUD is \(isExpected ? "hidden" : "shown")")
			}
			if let frozen { check(coordinator.freezer.isFrozen == frozen, "pointer is \(frozen ? "free" : "frozen")") }
			if let actions {
				check(recorder.actions == actions, "actions were \(recorder.actions) instead of \(actions)")
				recorder.actions = []
			}
			if let slid { try await checkLevel(slid, recorder) }
		}
	}

	private func checkLevel(_ slid: Double, _ recorder: Recorder) async throws {
		guard let (action, start) = recorder.start, let level = recorder.level else { return check(false, "no level was set") }

		let expected = min(max(start + slid, 0), 1)
		check(abs(level - expected) <= Self.tolerance, "\(action) was set to \(level) instead of \(expected)")
		guard let real = recorder.real else { return }

		try await Task.sleep(for: Self.settleTime)
		let readBack = real.sliderBegan(action) ?? -1
		print(String(format: "  %@: started at %.3f, set %.3f, read back %.3f", "\(action)", start, level, readBack))
		check(abs(readBack - level) <= Self.tolerance, "\(action) reads back as \(readBack)")
	}

	private func check(_ passed: Bool, _ message: String) {
		guard !passed else { return }

		failures += 1
		print("  FAILED: \(message)")
	}

	// MARK: Touches

	private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

	private static func frame(_ points: [[Double]]) -> TouchFrame {
		TouchFrame(time: now, touches: points.enumerated().map { TouchPoint(id: $0, x: $1[0], y: $1[1]) })
	}

	private static func frames(along path: [[Double]], seconds: Double) -> [[Double]] {
		let perSegment = max(1, Int(seconds / frameInterval) / max(1, path.count - 1))
		let between = zip(path, path.dropFirst()).flatMap { from, to in
			(0..<perSegment).map { step in zip(from, to).map { $0 + ($1 - $0) * Double(step) / Double(perSegment) } }
		}
		return between + path.suffix(1)
	}

	// MARK: Screenshots

	/// Only the window server can draw the panel's blur, so a plain colour stands in for it.
	private func saveHUD(as name: String) throws {
		guard let screenshots else { return }
		guard let panel = NSApp.windows.first(where: { $0.level == .screenSaver && $0.isVisible }), let view = panel.contentView,
			let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
		else { return print("  \(name): nothing on screen") }

		view.cacheDisplay(in: view.bounds, to: bitmap)
		let image = NSImage(size: view.bounds.size, flipped: false) { rect in
			NSColor.windowBackgroundColor.setFill()
			rect.fill()
			return bitmap.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
		}
		guard let data = image.tiffRepresentation, let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) else { return }

		try png.write(to: screenshots.appending(path: name))
		print("  \(name): panel \(panel.frame), pointer \(NSEvent.mouseLocation), screen \(panel.screen?.visibleFrame ?? .zero)")
	}
}

/// Points are [x, y] from 0 to 1, starting bottom left.
private struct Script: Decodable {
	let off: [String]? // parts of the default layout to switch off
	let bottom: SliderAction?
	let steps: [Step]

	var layout: Layout {
		var layout = Layout.everything
		let off = off ?? []
		if off.contains("left") { layout.left = nil }
		if off.contains("right") { layout.right = nil }
		layout.bottom = bottom
		layout.buttonsEnabled = !off.contains("buttons")
		layout.drawEnabled = !off.contains("draw")
		return layout
	}
}

private enum Step: Decodable {
	case key(held: Bool)
	case slide(path: [[Double]], seconds: Double)
	case fingers(at: [[Double]])
	case lift
	case click(decision: String)
	case wait(seconds: Double)
	case screenshot(name: String)
	/// `actions` are the ones since the last time they were checked. `slid` is how far a level should have moved.
	case expect(hud: Bool?, frozen: Bool?, actions: [String]?, slid: Double?)
}

/// Notes what the engine asks for and passes it on. Without a real performer nothing happens, and levels start in the middle.
private final class Recorder: ActionPerforming {
	private static let dryRunLevel = 0.5

	let real: ActionPerformer?
	var actions: [String] = []
	private(set) var start: (action: SliderAction, level: Double)?
	private(set) var level: Double?

	init(real: ActionPerformer?) { self.real = real }

	func perform(_ action: PadAction) {
		note("\(action)")
		real?.perform(action)
	}

	func sliderBegan(_ action: SliderAction) -> Double? {
		note("began \(action)")
		let isLevel = [.volume, .brightness, .keyboardBrightness].contains(action)
		let level = real == nil ? (isLevel ? Self.dryRunLevel : nil) : real?.sliderBegan(action)
		start = level.map { (action, $0) }
		self.level = nil
		return level
	}

	func sliderSet(_ action: SliderAction, level: Double) {
		self.level = level
		real?.sliderSet(action, level: level)
	}

	func sliderScroll(deltaPixels: Double, horizontal: Bool) { real?.sliderScroll(deltaPixels: deltaPixels, horizontal: horizontal) }

	func sliderStep(_ action: SliderAction, direction: Int) {
		note("\(action) \(direction)")
		real?.sliderStep(action, direction: direction)
	}

	func sliderEnded(_ action: SliderAction) {
		note("ended \(action)")
		real?.sliderEnded(action)
	}

	func feel(_ haptic: Haptic, on deviceID: Int) {
		print("  feels \(haptic)")
		real?.feel(haptic, on: deviceID)
	}

	private func note(_ action: String) {
		actions.append(action)
		print("  \(action)")
	}
}
