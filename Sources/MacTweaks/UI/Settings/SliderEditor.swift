import MacTweaksCore
import SwiftUI

struct SliderEditor: View {
	private static let groups = ["Levels", "Movement", "Your own"]

	let edge: PadEdge
	@Binding var action: SliderAction?

	/// Brings the old choice back when the edge is switched off and on again.
	@State private var lastAction: SliderAction?

	var body: some View {
		VStack(spacing: 0) {
			PartHeader(title: edge.title, isOn: Binding(get: { action != nil }, set: setOn)) {}

			Form {
				Section {
					if let action {
						Picker("Action", selection: kind(action)) { options }
					} else {
						Text("This edge of the trackpad works as usual.").foregroundStyle(.secondary)
					}
				} footer: {
					if action != nil { Text(hint).footnoteStyle() }
				}

				if case .custom(let up, let down) = action {
					Section("Each step") {
						ActionPicker(title: edge == .bottom ? "Slide right" : "Slide up", action: Binding(get: { up }, set: { action = .custom(up: $0, down: down) }))
					}

					Section { ActionPicker(title: edge == .bottom ? "Slide left" : "Slide down", action: Binding(get: { down }, set: { action = .custom(up: up, down: $0) })) }
				}
			}
			.formStyle(.grouped)
		}
	}

	private var hint: String { edge == .bottom ? "Slide a finger left or right along the bottom." : "Slide a finger up or down along the edge." }

	private var options: some View {
		ForEach(Self.groups, id: \.self) { group in
			Section(group) {
				ForEach(ActionCatalog.sliderActions.filter { ActionCatalog.group($0) == group }, id: \.self) {
					Label(ActionCatalog.title($0), systemImage: ActionCatalog.symbol($0))
				}
			}
		}
	}

	/// The picker compares kinds, so a filled-in custom action still selects "Custom".
	private func kind(_ action: SliderAction) -> Binding<SliderAction> {
		let emptyCustom = SliderAction.custom(up: .none, down: .none)
		return Binding { if case .custom = action { emptyCustom } else { action } } set: { self.action = $0 }
	}

	private func setOn(_ isOn: Bool) {
		if !isOn { lastAction = action }
		action = isOn ? lastAction ?? defaultAction : nil
	}

	private var defaultAction: SliderAction {
		switch edge {
		case .left: .brightness
		case .right: .volume
		case .bottom: .scroll
		}
	}
}
