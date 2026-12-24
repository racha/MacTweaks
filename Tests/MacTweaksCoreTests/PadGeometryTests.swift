import XCTest
@testable import MacTweaksCore

final class PadGeometryTests: XCTestCase {
	private let full = Layout(buttons: [PadButton(), PadButton(), PadButton()], left: .volume, right: .volume, bottom: .scroll)

	private func zone(_ x: Double, _ y: Double, _ layout: Layout) -> PadZone { PadGeometry.zone(at: CGPoint(x: x, y: y), in: layout) }

	func testZonesWithEverythingOn() {
		XCTAssertEqual(zone(0.01, 0.9, full), .button(0))
		XCTAssertEqual(zone(0.5, 0.9, full), .button(1))
		XCTAssertEqual(zone(1, 1, full), .button(2))
		XCTAssertEqual(zone(0.05, 0.78, full), .slider(.left))
		XCTAssertEqual(zone(0.95, 0.01, full), .slider(.right))
		XCTAssertEqual(zone(0.5, 0.1, full), .slider(.bottom))
		XCTAssertEqual(zone(0.5, 0.5, full), .draw)
	}

	func testPartsThatAreOffPassThrough() {
		let off = Layout(buttonsEnabled: false, buttons: [PadButton()], drawEnabled: false)
		for (x, y) in [(0.5, 0.9), (0.05, 0.9), (0.05, 0.5), (0.95, 0.5), (0.5, 0.1), (0.5, 0.5)] { XCTAssertEqual(zone(x, y, off), .passthrough) }
		XCTAssertEqual(zone(0.5, 0.9, Layout()), .passthrough, "no buttons")

		var noRow = full
		noRow.buttonsEnabled = false
		XCTAssertEqual(zone(0.05, 0.9, noRow), .passthrough, "sliders still end below the top row")
		XCTAssertEqual(zone(0.05, 0.7, noRow), .slider(.left))
	}

	func testWeightsCountOnlyUpToThreeButtons() {
		var layout = Layout(buttons: [PadButton(weight: 2), PadButton(), PadButton()])
		XCTAssertEqual(PadGeometry.rect(for: .button(0), in: layout).width, 0.5, accuracy: 1e-9)
		XCTAssertEqual(zone(0.49, 0.9, layout), .button(0))
		XCTAssertEqual(zone(0.51, 0.9, layout), .button(1))

		layout.buttons.append(PadButton())
		XCTAssertEqual(PadGeometry.rect(for: .button(0), in: layout).width, 0.25, accuracy: 1e-9)
		XCTAssertEqual(zone(0.3, 0.9, layout), .button(1))
	}

	func testRectsAgreeWithZonesAndFillThePad() {
		for count in 1...8 {
			var layout = full
			layout.buttons = (1...count).map { PadButton(weight: Double($0)) }
			let zones = (0..<count).map { PadZone.button($0) } + [.slider(.left), .slider(.right), .slider(.bottom), .draw]
			var area = 0.0
			for zone in zones {
				let rect = PadGeometry.rect(for: zone, in: layout)
				area += rect.width * rect.height
				XCTAssertEqual(PadGeometry.zone(at: CGPoint(x: rect.midX, y: rect.midY), in: layout), zone)
			}
			XCTAssertEqual(area, 1, accuracy: 1e-9)
		}
		XCTAssertEqual(PadGeometry.rect(for: .button(9), in: full), .zero)
	}
}
