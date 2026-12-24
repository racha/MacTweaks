extension Templates {
	private static let shiftedZoom = SliderAction.custom(up: press(.period, .command, .shift), down: press(.comma, .command, .shift))
	private static let previousNextArrows = SliderAction.custom(up: press(.right), down: press(.left))
	private static let plainKeyZoom = SliderAction.custom(up: press(.equal), down: press(.minus))

	static let apps = assistants + browsers + developer + system + iWork + creative + work + microsoft

	private static let assistants = [
		app("Claude", "com.anthropic.claudefordesktop", [
			button("New", "square.and.pencil", press(.n, .command)),
			button("Commands", "command", press(.k, .command)),
			button("Sidebar", "sidebar.left", press(.b, .command)),
			button("Find", "magnifyingglass", press(.f, .command)),
			button("Screenshot", "camera.viewfinder", .screenshotSelection),
			button("Paste", "doc.on.clipboard", .paste),
		], left: .zoom, right: .scroll, shapes: [shape("Circle", press(.n, .command))]),

		// The app now called ChatGPT kept Codex's bundle ID; com.openai.chat is ChatGPT Classic.
		app("ChatGPT Classic", "com.openai.chat", [
			button("Quick chat", "bubble.left.and.text.bubble.right", press(.space, .option)),
			button("Stop", "stop.fill", press(.period, .command)),
			button("Find", "magnifyingglass", press(.f, .command)),
			button("Copy", "doc.on.doc", .copy),
			button("Paste", "doc.on.clipboard", .paste),
		], left: .volume, right: .scroll, shapes: [shape("V", .paste)]),

		app("ChatGPT and Codex", "com.openai.codex", [
			button("New chat", "square.and.pencil", press(.n, .command)),
			button("Commands", "command", press(.p, .command, .shift)),
			button("Terminal", "terminal", press(.grave, .control)),
			button("Review", "plus.forwardslash.minus", press(.g, .control, .shift)),
			button("Files", "doc.text.magnifyingglass", press(.p, .command)),
			button("File tree", "list.bullet.indent", press(.e, .command, .shift)),
			button("Side chat", "bubble.right", press(.s, .command, .option)),
		], left: .zoom, right: .scroll, bottom: .switchTabs, shapes: [shape("Swipe left", .back), shape("Swipe right", .forward)]),
	]

	private static let browsers = [
		app("Safari", "com.apple.Safari", [
			button("Back", "chevron.left", .back),
			button("Forward", "chevron.right", .forward),
			button("Address", "link", press(.l, .command)),
			button("New tab", "plus.square", .newTab),
			button("All tabs", "square.grid.2x2", press(.backslash, .command, .shift)),
			button("Reader", "doc.plaintext", press(.r, .command, .shift)),
			button("Read later", "eyeglasses", press(.d, .command, .shift)),
		], left: .zoom, right: .scroll, bottom: .switchTabs, shapes: [shape("Circle", .reload), shape("Swipe down", .closeTab)]),

		app("Chrome", "com.google.Chrome", [
			button("Back", "chevron.left", .back),
			button("Reload", "arrow.clockwise", .reload),
			button("New tab", "plus.square", .newTab),
			button("Reopen tab", "arrow.uturn.backward.square", press(.t, .command, .shift)),
			button("Bookmark", "star", press(.d, .command)),
			button("History", "clock", press(.y, .command)),
			button("Downloads", "arrow.down.circle", press(.j, .command, .shift)),
			button("Dev tools", "chevron.left.forwardslash.chevron.right", press(.i, .command, .option)),
		], left: .zoom, right: .scroll, bottom: .switchTabs, shapes: [shape("Swipe left", .back), shape("Swipe right", .forward)]),
	]

	private static let developer = [
		app("Xcode", "com.apple.dt.Xcode", [
			button("Run", "play.fill", press(.r, .command)),
			button("Stop", "stop.fill", press(.period, .command)),
			button("Build", "hammer", press(.b, .command)),
			button("Test", "checkmark.diamond", press(.u, .command)),
			button("Open file", "doc.text.magnifyingglass", press(.o, .command, .shift)),
			button("Navigator", "sidebar.left", press(.zero, .command)),
			button("Console", "rectangle.bottomthird.inset.filled", press(.y, .command, .shift)),
			button("Preview", "eye", press(.p, .command, .option)),
		], left: .undoRedo, right: .scroll, shapes: [shape("Triangle", press(.r, .command)), shape("Tick", press(.u, .command))]),

		app("VS Code", "com.microsoft.VSCode", [
			button("Commands", "command", press(.p, .command, .shift)),
			button("Open file", "doc.text.magnifyingglass", press(.p, .command)),
			button("Terminal", "terminal", press(.grave, .control)),
			button("Sidebar", "sidebar.left", press(.b, .command)),
			button("Comment", "text.bubble", press(.slash, .command)),
			button("Format", "text.alignleft", press(.f, .shift, .option)),
			button("Split", "rectangle.split.2x1", press(.backslash, .command)),
			button("Git", "arrow.triangle.branch", press(.g, .control, .shift)),
		], left: .zoom, right: .scroll, bottom: .custom(up: press(.minus, .control, .shift), down: press(.minus, .control))),

		app("Cursor", "com.todesktop.230313mzl4w4u92", [
			button("Agent", "sparkles", press(.i, .command)),
			button("Mode", "slider.horizontal.3", press(.period, .command)),
			button("Model", "cpu", press(.slash, .command)),
			button("Add to chat", "text.badge.plus", press(.l, .command, .shift)),
			button("Accept", "checkmark", press(.returnKey, .command)),
			button("Reject", "xmark", press(.delete, .command, .shift)),
			button("Commands", "command", press(.p, .command, .shift)),
		], left: .undoRedo, right: .scroll, shapes: [shape("Tick", press(.returnKey, .command))]),

		app("Terminal", "com.apple.Terminal", [
			button("New tab", "plus.square", .newTab),
			button("Split", "rectangle.split.1x2", press(.d, .command)),
			button("Stop", "stop.fill", press(.period, .command)),
			button("Clear", "eraser", press(.k, .command)),
			button("History", "clock.arrow.circlepath", press(.r, .control)),
			button("Find", "magnifyingglass", press(.f, .command)),
		], left: .zoom, right: .custom(up: press(.up, .command), down: press(.down, .command)), bottom: .switchTabs),
	]

	private static let system = [
		app("Finder", "com.apple.finder", [
			button("Back", "chevron.left", .back),
			button("Up", "arrow.up", press(.up, .command)),
			button("Quick Look", "eye", press(.y, .command)),
			button("Info", "info.circle", press(.i, .command)),
			button("New folder", "folder.badge.plus", press(.n, .command, .shift)),
			button("Go to", "arrow.right.circle", press(.g, .command, .shift)),
			button("Downloads", "arrow.down.circle", press(.l, .command, .option)),
		], left: .volume, right: .scroll, bottom: .switchTabs, shapes: [shape("Swipe up", press(.up, .command))]),

		app("Mail", "com.apple.mail", [
			button("New", "square.and.pencil", press(.n, .command)),
			button("Reply", "arrowshape.turn.up.left", press(.r, .command)),
			button("Reply all", "arrowshape.turn.up.left.2", press(.r, .command, .shift)),
			button("Forward", "arrowshape.turn.up.right", press(.f, .command, .shift)),
			button("Archive", "archivebox", press(.a, .control, .command)),
			button("Unread", "envelope.badge", press(.u, .command, .shift)),
			button("Get mail", "tray.and.arrow.down", press(.n, .command, .shift)),
		], left: .undoRedo, right: .scroll, shapes: [shape("Swipe left", press(.a, .control, .command)), shape("Swipe right", press(.r, .command))]),

		app("Notes", "com.apple.Notes", [
			button("New note", "square.and.pencil", press(.n, .command)),
			button("Checklist", "checklist", press(.l, .command, .shift)),
			button("Check off", "checkmark.circle", press(.u, .command, .shift)),
			button("Heading", "textformat.size", press(.h, .command, .shift)),
			button("Table", "tablecells", press(.t, .command, .option)),
			button("Attach", "paperclip", press(.a, .command, .shift)),
			button("Search", "magnifyingglass", press(.f, .command, .option)),
		], left: shiftedZoom, right: .scroll, bottom: .undoRedo, shapes: [shape("Tick", press(.u, .command, .shift))]),

		app("Messages", "com.apple.MobileSMS", [
			button("New", "square.and.pencil", press(.n, .command)),
			button("Reply", "arrowshape.turn.up.left", press(.r, .command)),
			button("Tapback", "hand.thumbsup", press(.t, .command)),
			button("Edit", "pencil", press(.e, .command)),
			button("Unread", "message.badge", press(.u, .command, .shift)),
			button("Hide alerts", "bell.slash", press(.m, .command, .option)),
		], left: .custom(up: .previousTab, down: .nextTab), right: .scroll),

		app("Music", "com.apple.Music", [
			button("Previous", "backward.fill", .previousTrack),
			button("Play/Pause", "playpause.fill", .playPause),
			button("Next", "forward.fill", .nextTrack),
			button("Now playing", "music.note.list", press(.l, .command)),
			button("Queue", "list.bullet", press(.u, .command, .option)),
			button("Full player", "arrow.up.left.and.arrow.down.right", press(.f, .command, .shift)),
		], left: .scroll, right: .volume, bottom: .trackPosition),

		app("Spotify", "com.spotify.client", [
			button("Previous", "backward.fill", .previousTrack),
			button("Play/Pause", "playpause.fill", .playPause),
			button("Next", "forward.fill", .nextTrack),
			button("Like", "heart", press(.b, .shift, .option)),
			button("Shuffle", "shuffle", press(.s, .option)),
			button("Repeat", "repeat", press(.r, .option)),
			button("Search", "magnifyingglass", press(.k, .command)),
			button("Queue", "list.bullet", press(.q, .shift, .option)),
		], left: .scroll, right: .volume, bottom: .trackPosition, shapes: [shape("V", press(.b, .shift, .option))]),

		app("Photos", "com.apple.Photos", [
			button("Edit", "slider.horizontal.3", press(.returnKey)),
			button("Enhance", "wand.and.stars", press(.e, .command)),
			button("Rotate", "rotate.left", press(.r, .command)),
			button("Favorite", "heart", press(.period)),
			button("Info", "info.circle", press(.i, .command)),
			button("Export", "square.and.arrow.up", press(.e, .command, .shift)),
		], left: .undoRedo, right: .zoom, bottom: previousNextArrows, shapes: [shape("Tick", press(.period))]),
	]

	private static let iWork = [
		app("Pages", "com.apple.Pages", [
			button("Bold", "bold", press(.b, .command)),
			button("Highlight", "highlighter", press(.h, .command, .shift)),
			button("Comment", "text.bubble", press(.k, .command, .shift)),
			button("Link", "link", press(.k, .command)),
			button("Page break", "doc.badge.plus", press(.returnKey, .command)),
			button("Word count", "number", press(.w, .command, .shift)),
			button("Inspector", "sidebar.right", press(.i, .command, .option)),
		], left: .custom(up: press(.equal, .command), down: press(.minus, .command)), right: shiftedZoom, bottom: .undoRedo),

		app("Keynote", "com.apple.Keynote", [
			button("Play", "play.fill", press(.p, .command, .option)),
			button("New slide", "plus.rectangle", press(.n, .command, .shift)),
			button("Duplicate", "plus.square.on.square", press(.d, .command)),
			button("Skip slide", "eye.slash", press(.h, .command, .shift)),
			button("Group", "square.on.square.dashed", press(.g, .command, .option)),
			button("Comment", "text.bubble", press(.k, .command, .shift)),
		], left: .custom(up: press(.f, .command, .option, .shift), down: press(.b, .command, .option, .shift)), right: shiftedZoom, bottom: .undoRedo,
		shapes: [shape("Triangle", press(.p, .command, .option))]),

		app("Numbers", "com.apple.Numbers", [
			button("New sheet", "plus.rectangle", press(.n, .command, .shift)),
			button("Filters", "line.3.horizontal.decrease.circle", press(.f, .command, .option)),
			button("Sort", "arrow.up.arrow.down", press(.r, .command, .shift)),
			button("Autofill", "square.and.arrow.down.on.square", press(.backslash, .command)),
			button("Merge", "rectangle.arrowtriangle.2.inward", press(.m, .control, .command)),
			button("Paste result", "equal.square", press(.v, .command, .shift)),
		], left: .undoRedo, right: shiftedZoom, bottom: .custom(up: press(.rightBracket, .command, .shift), down: press(.leftBracket, .command, .shift))),
	]

	private static let creative = [
		app("Final Cut Pro", "com.apple.FinalCut", [
			button("Blade", "scissors", press(.b, .command)),
			button("Append", "text.append", press(.e)),
			button("Insert", "arrow.down.to.line", press(.w)),
			button("Connect", "link", press(.q)),
			button("Marker", "bookmark", press(.m)),
			button("Transition", "square.righthalf.filled", press(.t, .command)),
			button("Snapping", "arrow.right.and.line.vertical.and.arrow.left", press(.n)),
			button("Full screen", "arrow.up.left.and.arrow.down.right", press(.f, .command, .shift)),
		], left: .custom(up: press(.semicolon), down: press(.quote)), right: .zoom, bottom: previousNextArrows,
		shapes: [shape("Swipe left", press(.leftBracket, .option)), shape("Swipe right", press(.rightBracket, .option))]),

		app("Logic Pro", "com.apple.logic10", [
			button("To start", "backward.end.fill", press(.returnKey)),
			button("Play/Stop", "playpause.fill", press(.space)),
			button("Record", "record.circle", press(.r)),
			button("Cycle", "repeat", press(.c)),
			button("Metronome", "metronome", press(.k)),
			button("Mixer", "slider.vertical.3", press(.x)),
			button("Split", "scissors", press(.t, .command)),
			button("Quantize", "square.grid.3x3", press(.q)),
		], left: .undoRedo, right: .custom(up: press(.right, .command), down: press(.left, .command)), bottom: .custom(up: press(.period), down: press(.comma))),

		app("Figma", "com.figma.Desktop", [
			button("Actions", "command", press(.slash, .command)),
			button("Auto layout", "rectangle.split.3x1", press(.a, .shift)),
			button("Component", "square.on.circle", press(.k, .command, .option)),
			button("Replace", "arrow.triangle.2.circlepath", press(.r, .command, .shift)),
			button("Outlines", "square.dashed", press(.o, .command, .shift)),
			button("Hide UI", "eye.slash", press(.backslash, .command)),
			button("Export", "square.and.arrow.up", press(.e, .command, .shift)),
		], left: .custom(up: press(.rightBracket, .command), down: press(.leftBracket, .command)), right: .zoom, bottom: .undoRedo),

		app("Photoshop", "com.adobe.Photoshop", [
			button("New layer", "plus.square", press(.n, .command, .shift)),
			button("Copy layer", "plus.square.on.square", press(.j, .command)),
			button("Merge", "square.stack.3d.down.right", press(.e, .command)),
			button("Transform", "crop.rotate", press(.t, .command)),
			button("Deselect", "rectangle.dashed", press(.d, .command)),
			button("Fit", "arrow.up.left.and.down.right.magnifyingglass", press(.zero, .command)),
		], left: .custom(up: press(.rightBracket), down: press(.leftBracket)), right: .zoom, bottom: .undoRedo, shapes: [shape("Z", .undo)]),

		app("Premiere Pro", "com.adobe.PremierePro", [
			button("Cut", "scissors", press(.k, .command)),
			button("Trim start", "arrow.left.to.line", press(.q)),
			button("Trim end", "arrow.right.to.line", press(.w)),
			button("Mark in", "chevron.left.to.line", press(.i)),
			button("Mark out", "chevron.right.to.line", press(.o)),
			button("Marker", "bookmark", press(.m)),
			button("Ripple del", "delete.right", press(.forwardDelete, .shift)),
		], left: .volume, right: plainKeyZoom, bottom: previousNextArrows, shapes: [shape("Caret", press(.k, .command))]),

		app("After Effects", "com.adobe.AfterEffects", [
			button("Split layer", "scissors", press(.d, .command, .shift)),
			button("Precompose", "square.stack.3d.up", press(.c, .command, .shift)),
			button("Duplicate", "plus.square.on.square", press(.d, .command)),
			button("Ease in", "arrow.down.right", press(.f9, .shift)),
			button("Ease out", "arrow.up.right", press(.f9, .command, .shift)),
			button("Comp setup", "gearshape", press(.k, .command)),
			button("Render list", "film.stack", press(.zero, .command, .option)),
		], left: .undoRedo, right: plainKeyZoom, bottom: .custom(up: press(.right, .command), down: press(.left, .command))),
	]

	private static let work = [
		app("Slack", "com.tinyspeck.slackmacgap", [
			button("Jump to", "magnifyingglass", press(.k, .command)),
			button("New", "square.and.pencil", press(.n, .command)),
			button("Unreads", "tray.full", press(.a, .command, .shift)),
			button("Threads", "bubble.left.and.bubble.right", press(.t, .command, .shift)),
			button("Activity", "bell", press(.m, .command, .shift)),
			button("Huddle", "headphones", press(.h, .command, .shift)),
			button("Mute", "mic.slash", press(.space, .command, .shift)),
		], left: .custom(up: press(.up, .option), down: press(.down, .option)), right: .scroll, shapes: [shape("Swipe left", .back), shape("Swipe right", .forward)]),

		app("Zoom", "us.zoom.xos", [
			button("Mute", "mic.slash", press(.a, .command, .shift)),
			button("Video", "video", press(.v, .command, .shift)),
			button("Share", "rectangle.on.rectangle", press(.s, .command, .shift)),
			button("Chat", "message", press(.h, .command, .shift)),
			button("People", "person.2", press(.u, .command)),
			button("Raise hand", "hand.raised", press(.y, .option)),
			button("View", "square.grid.2x2", press(.w, .command, .shift)),
		], left: .brightness, right: .volume, bottom: .custom(up: press(.n, .control), down: press(.p, .control))),

		app("Notion", "notion.id", [
			button("Search", "magnifyingglass", press(.p, .command)),
			button("New page", "square.and.pencil", press(.n, .command)),
			button("Heading", "textformat.size", press(.one, .command, .option)),
			button("To-do", "checkmark.square", press(.four, .command, .option)),
			button("Toggle", "chevron.right.square", press(.seven, .command, .option)),
			button("Code", "curlybraces", press(.eight, .command, .option)),
			button("Comment", "text.bubble", press(.m, .command, .shift)),
		], left: .zoom, right: .scroll, bottom: .undoRedo, shapes: [shape("Swipe left", .back), shape("Swipe right", .forward)]),
	]

	private static let microsoft = [
		app("Word", "com.microsoft.Word", [
			button("Bold", "bold", press(.b, .command)),
			button("Heading 1", "textformat.size.larger", press(.one, .command, .option)),
			button("Heading 2", "textformat.size.smaller", press(.two, .command, .option)),
			button("Bullets", "list.bullet", press(.l, .command, .shift)),
			button("Comment", "text.bubble", press(.a, .command, .option)),
			button("Track edits", "pencil.and.outline", press(.e, .command, .shift)),
			button("Page break", "doc.badge.plus", press(.returnKey, .command)),
		], left: .zoom, right: .scroll),

		app("Excel", "com.microsoft.Excel", [
			button("AutoSum", "sum", press(.t, .command, .shift)),
			button("Filter", "line.3.horizontal.decrease.circle", press(.f, .command, .shift)),
			button("Format", "paintbrush", press(.one, .command)),
			button("Fill down", "arrow.down.square", press(.d, .command)),
			button("Fill right", "arrow.right.square", press(.r, .command)),
			button("Table", "tablecells", press(.t, .command)),
			button("Paste as", "doc.on.clipboard", press(.v, .control, .command)),
		], left: .volume, right: .scroll, bottom: .custom(up: press(.right, .option), down: press(.left, .option))),

		app("PowerPoint", "com.microsoft.Powerpoint", [
			button("Present", "play.fill", press(.returnKey, .command, .shift)),
			button("Presenter", "person.crop.rectangle", press(.returnKey, .option)),
			button("New slide", "plus.rectangle", press(.n, .command, .shift)),
			button("Duplicate", "plus.square.on.square", press(.d, .command, .shift)),
			button("Group", "square.on.square.dashed", press(.g, .command, .option)),
			button("Comment", "text.bubble", press(.m, .command, .shift)),
		], left: .custom(up: press(.f, .command, .option, .shift), down: press(.b, .command, .option, .shift)), right: .zoom, shapes: [shape("Triangle", press(.returnKey, .command, .shift))]),
	]
}
