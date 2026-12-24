import CoreGraphics
import Foundation

public struct PadButton: Codable, Identifiable, Equatable {
	public static let weightRange = 0.5...3.0

	public var id: UUID
	public var title: String
	public var symbol: String
	public var action: PadAction
	public var weight: Double

	public init(id: UUID = UUID(), title: String = "", symbol: String = "circle", action: PadAction = .none, weight: Double = 1) {
		self.id = id
		self.title = title
		self.symbol = symbol
		self.action = action
		self.weight = weight
	}

	var clampedWeight: Double { min(max(weight, Self.weightRange.lowerBound), Self.weightRange.upperBound) }
}

public struct Shape: Codable, Identifiable, Equatable {
	public var id: UUID
	public var name: String
	public var action: PadAction
	public var samples: [[CGPoint]]

	public init(id: UUID = UUID(), name: String = "", action: PadAction = .none, samples: [[CGPoint]] = []) {
		self.id = id
		self.name = name
		self.action = action
		self.samples = samples
	}
}

public struct Layout: Codable, Identifiable, Equatable {
	public static let maxButtons = 8

	public var id: UUID
	public var name: String
	public var bundleID: String? // nil = Everything
	public var buttonsEnabled: Bool
	public var buttons: [PadButton]
	public var left: SliderAction? // nil = part off
	public var right: SliderAction?
	public var bottom: SliderAction?
	public var drawEnabled: Bool
	public var shapes: [Shape]

	public init(
		id: UUID = UUID(), name: String = "", bundleID: String? = nil,
		buttonsEnabled: Bool = true, buttons: [PadButton] = [],
		left: SliderAction? = nil, right: SliderAction? = nil, bottom: SliderAction? = nil,
		drawEnabled: Bool = true, shapes: [Shape] = []
	) {
		self.id = id
		self.name = name
		self.bundleID = bundleID
		self.buttonsEnabled = buttonsEnabled
		self.buttons = buttons
		self.left = left
		self.right = right
		self.bottom = bottom
		self.drawEnabled = drawEnabled
		self.shapes = shapes
	}

	public init(from decoder: Decoder) throws {
		let values = try decoder.container(keyedBy: CodingKeys.self)
		id = try values.decode(UUID.self, forKey: .id)
		name = try values.decode(String.self, forKey: .name)
		bundleID = try values.decodeIfPresent(String.self, forKey: .bundleID)
		buttons = try values.decode([PadButton].self, forKey: .buttons).prefix(Self.maxButtons).map { button in
			var button = button
			button.weight = button.clampedWeight
			return button
		}
		buttonsEnabled = try values.decode(Bool.self, forKey: .buttonsEnabled) && !buttons.isEmpty
		left = try values.decodeIfPresent(SliderAction.self, forKey: .left)
		right = try values.decodeIfPresent(SliderAction.self, forKey: .right)
		bottom = try values.decodeIfPresent(SliderAction.self, forKey: .bottom)
		drawEnabled = try values.decode(Bool.self, forKey: .drawEnabled)
		shapes = try values.decode([Shape].self, forKey: .shapes)
	}
}
