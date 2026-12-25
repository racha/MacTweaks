/// Changes to the widgets that wait for "Apply changes", because each change of their spaces restarts the Dock.
public struct BarEdit: Equatable {
	/// What the Dock has.
	public private(set) var applied: BarConfig
	/// What it gets next. Nil when nothing is waiting.
	public private(set) var draft: [WidgetKind]?

	public var shown: BarConfig { BarConfig(enabled: applied.enabled, widgets: draft ?? applied.widgets) }

	public init(applied: BarConfig, draft: [WidgetKind]? = nil) {
		self.applied = applied
		self.draft = draft
	}

	/// While Bar is off the Dock isn't touched, so nothing has to wait.
	public mutating func change(to widgets: [WidgetKind]) {
		let next = BarConfig(enabled: applied.enabled, widgets: widgets)
		if applied.enabled { draft = next.widgets == applied.widgets ? nil : next.widgets } else { applied = next }
	}

	public mutating func apply() {
		applied = shown
		draft = nil
	}

	public mutating func discard() { draft = nil }

	/// Takes what is waiting along, so the Dock changes once.
	public mutating func setEnabled(_ isEnabled: Bool) {
		apply()
		applied.enabled = isEnabled
	}

	/// At once, also from what is waiting.
	public mutating func remove(_ kind: WidgetKind) {
		let next = draft?.filter { $0 != kind }
		applied.widgets.removeAll { $0 == kind }
		draft = next == applied.widgets ? nil : next
	}
}
