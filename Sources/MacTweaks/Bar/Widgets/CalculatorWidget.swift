import MacTweaksCore
import SwiftUI

@MainActor
final class CalculatorWidget: BarWidget {
	let kind = WidgetKind.calculator
	let clickOpensCard = true
	let cardTakesKeyboard = true
	var value: String { calculator.entries.first.map { "Last result \($0.result)" } ?? "" }
	var tile: AnyView { AnyView(CalculatorTile(calculator: calculator)) }
	var card: AnyView { AnyView(CalculatorCard(calculator: calculator)) }

	private let calculator = Calculator()

	init(folder: URL) {}
}

@MainActor
@Observable
private final class Calculator {
	struct Entry: Identifiable {
		let id = UUID()
		let sum: String
		let result: String
	}

	private static let maxEntries = 5

	var sum = ""
	private(set) var entries: [Entry] = []

	var result: String? { Calculation.result(of: sum).map { Calculation.text(of: $0) } }

	func store() {
		guard let result else { return }

		entries = Array(([Entry(sum: sum, result: result)] + entries).prefix(Self.maxEntries))
		sum = ""
	}
}

private struct CalculatorTile: View {
	let calculator: Calculator

	@Environment(\.tileSize) private var size

	var body: some View {
		let last = calculator.entries.first?.result
		VStack(spacing: size.height * 0.02) {
			if let last { Text(last).font(Look.font(0.2, of: size)).foregroundStyle(.white).monospacedDigit().lineLimit(1).padding(.horizontal, size.height * 0.12) }

			LookCircle(symbol: "circle.grid.3x3.fill", diameter: size.height * (last == nil ? 0.76 : 0.56), fill: Look.orange)
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
	}
}

private struct CalculatorCard: View {
	@Bindable var calculator: Calculator

	@State private var copied: UUID?
	@FocusState private var isFocused: Bool

	var body: some View {
		LookCard(kind: .calculator, tint: Look.orange) {
			if !calculator.sum.isEmpty { LookValue(text: calculator.result.map { "= \($0)" } ?? "No result").foregroundStyle(calculator.result == nil ? Look.secondary : Look.orange) }

			TextField("Sum, such as 12 * (3 + 4)", text: $calculator.sum)
				.lookField()
				.focused($isFocused)
				.onSubmit {
					calculator.store()
					isFocused = true
				}

			if !calculator.entries.isEmpty {
				VStack(alignment: .leading, spacing: 8) {
					LookNote(text: "Click a result to copy it.")

					ForEach(calculator.entries) { entry in
						Button { copy(entry) } label: { EntryRow(entry: entry, isCopied: copied == entry.id) }.buttonStyle(.plain).help("Copy \(entry.result)")
					}
				}
			}
		}
		.onAppear { isFocused = true }
	}

	private func copy(_ entry: Calculator.Entry) {
		NSPasteboard.general.clearContents()
		if NSPasteboard.general.setString(entry.result, forType: .string) { copied = entry.id }
	}
}

private struct EntryRow: View {
	let entry: Calculator.Entry
	let isCopied: Bool

	var body: some View {
		HStack {
			Text(entry.sum).foregroundStyle(Look.secondary).truncationMode(.head)

			Spacer()

			Text(entry.result).fontWeight(.semibold).monospacedDigit().layoutPriority(1)
			Image(systemName: isCopied ? "checkmark" : "doc.on.doc").foregroundStyle(Look.secondary).accessibilityLabel(isCopied ? "Copied" : "Copy")
		}
		.lineLimit(1)
		.contentShape(.rect)
	}
}
