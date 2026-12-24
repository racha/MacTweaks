import MacTweaksCore

/// Every kind and its class. Each widget lives in its own file.
@MainActor
enum BarWidgets {
	static func type(of kind: WidgetKind) -> BarWidget.Type {
		switch kind {
		case .nowPlaying: NowPlayingWidget.self
		case .timer: TimerWidget.self
		case .battery: BatteryWidget.self
		case .upNext: UpNextWidget.self
		case .activity: ActivityWidget.self
		case .sound: SoundWidget.self
		case .keepAwake: KeepAwakeWidget.self
		case .clipboard: ClipboardWidget.self
		case .calculator: CalculatorWidget.self
		case .note: NoteWidget.self
		}
	}
}

extension WidgetKind {
	var title: String {
		switch self {
		case .nowPlaying: "Now Playing"
		case .timer: "Timer"
		case .battery: "Battery"
		case .upNext: "Up Next"
		case .activity: "Activity"
		case .sound: "Sound"
		case .keepAwake: "Keep Awake"
		case .clipboard: "Clipboard"
		case .calculator: "Calculator"
		case .note: "Note"
		}
	}

	var symbol: String {
		switch self {
		case .nowPlaying: "music.note"
		case .timer: "timer"
		case .battery: "battery.100percent"
		case .upNext: "calendar"
		case .activity: "chart.bar.fill"
		case .sound: "speaker.wave.2.fill"
		case .keepAwake: "cup.and.saucer.fill"
		case .clipboard: "doc.on.clipboard"
		case .calculator: "plus.forwardslash.minus"
		case .note: "note.text"
		}
	}

	/// One line for the settings.
	var summary: String {
		switch self {
		case .nowPlaying: "The current song, with playback controls."
		case .timer: "Counts down from the time you choose."
		case .battery: "Charge and time left."
		case .upNext: "Your next calendar event."
		case .activity: "Processor and memory use."
		case .sound: "Volume, mute and output."
		case .keepAwake: "Stops your Mac from going to sleep."
		case .clipboard: "The last texts you copied."
		case .calculator: "Quick sums."
		case .note: "One note, always at hand."
		}
	}
}
