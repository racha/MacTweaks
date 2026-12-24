import XCTest
@testable import MacTweaksCore

final class TemplatesTests: XCTestCase {
	private let templates = Templates.all
	private let maxTitleLength = 12

	private let blankID = UUID()

	/// The layout without its names and ids, so two templates can be compared by what they do.
	private func content(of layout: Layout) -> Layout {
		var layout = layout
		(layout.id, layout.name, layout.bundleID) = (blankID, "", nil)
		for index in layout.buttons.indices { layout.buttons[index].id = blankID }
		for index in layout.shapes.indices { layout.shapes[index].id = blankID }
		return layout
	}

	func testNames() {
		XCTAssertEqual(templates.filter(\.isApp).map(\.name).sorted(), [
			"After Effects", "ChatGPT Classic", "ChatGPT and Codex", "Chrome", "Claude", "Cursor", "Excel", "Figma", "Final Cut Pro", "Finder", "Keynote", "Logic Pro",
			"Mail", "Messages", "Music", "Notes", "Notion", "Numbers", "Pages", "Photos", "Photoshop", "PowerPoint", "Premiere Pro", "Safari", "Slack",
			"Spotify", "Terminal", "VS Code", "Word", "Xcode", "Zoom",
		])
		XCTAssertEqual(templates.filter { !$0.isApp }.map(\.name), [
			"Media", "Everyday", "Windows and Spaces", "Browsing", "Writing", "Reading", "Screenshots", "Presenter", "Video", "Mac Controls", "Minimal",
		])
		XCTAssertEqual(templates.count, 42)
	}

	func testIDsAreUnique() {
		XCTAssertEqual(Set(templates.map(\.id)).count, templates.count)
		let bundleIDs = templates.compactMap(\.layout.bundleID)
		XCTAssertEqual(Set(bundleIDs).count, bundleIDs.count)
	}

	func testLimits() {
		for template in templates {
			let (name, layout) = (template.name, template.layout)
			let sliders = [layout.left, layout.right, layout.bottom].compactMap { $0 }
			XCTAssertEqual(layout.name, name)
			XCTAssertEqual(layout.bundleID != nil, template.isApp, name)
			XCTAssertTrue((1...Layout.maxButtons).contains(layout.buttons.count), name)
			XCTAssertLessThanOrEqual(layout.shapes.count, 2, name)
			XCTAssertEqual(Set(sliders).count, sliders.count, name)
			if template.isApp { XCTAssertTrue(layout.buttons.count >= 3 && sliders.count >= 2, name) }

			for button in layout.buttons {
				XCTAssertTrue((1...maxTitleLength).contains(button.title.count), "\(name): \(button.title)")
				XCTAssertFalse(button.symbol.isEmpty || button.action == .none, "\(name): \(button.title)")
			}
			XCTAssertEqual(Set(layout.buttons.map(\.title)).count, layout.buttons.count, name)
			XCTAssertEqual(Set(layout.buttons.map(\.action)).count, layout.buttons.count, name)
		}
	}

	func testNoTwoTemplatesAreTheSame() {
		for (index, template) in templates.enumerated() {
			for other in templates.dropFirst(index + 1) { XCTAssertNotEqual(content(of: template.layout), content(of: other.layout), "\(template.name) and \(other.name)") }
		}
	}

	func testRoundTripThroughLayoutFile() throws {
		for template in templates {
			let decoded = try LayoutFile.decode(LayoutFile.encode(template.layout))
			XCTAssertEqual(decoded.name, template.layout.name)
			XCTAssertEqual(decoded.bundleID, template.layout.bundleID)
			XCTAssertEqual(content(of: decoded), content(of: template.layout), template.name)
		}
	}

	func testVersionedAdobeAppsFindTheirLayout() throws {
		let config = Config(layouts: [.everything] + templates.filter(\.isApp).map(\.layout))
		XCTAssertEqual(config.layout(forFrontApp: "com.adobe.PremierePro.25").name, "Premiere Pro")
		XCTAssertEqual(config.layout(forFrontApp: "com.adobe.AfterEffects.application").name, "After Effects")
	}
}
