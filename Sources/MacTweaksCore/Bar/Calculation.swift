import Foundation

/// A small calculator: + - * / ^ ( ) and % for hundredths.
public enum Calculation {
	/// Nil for anything that isn't a complete sum with a finite result.
	public static func result(of text: String) -> Double? {
		var parser = Parser(text)
		guard let result = try? parser.sum(), parser.isAtEnd else { return nil }

		// Turns -0 into 0.
		return result + 0
	}

	/// 15 digits hide the rounding errors of binary fractions, such as in 0.1 + 0.2.
	/// No grouping, because the calculator would read it as a decimal separator.
	public static func text(of result: Double, locale: Locale = .current) -> String {
		String(format: "%.15g", result).replacingOccurrences(of: ".", with: locale.decimalSeparator ?? ".")
	}
}

private struct Parser {
	private struct Failure: Error {}

	private static let maxDepth = 100

	private let characters: [Character]
	private var index = 0
	private var depth = 0

	init(_ text: String) { characters = Array(text) }

	var isAtEnd: Bool { !characters[index...].contains { !$0.isWhitespace } }

	mutating func sum() throws -> Double {
		var result = try product()
		while let sign = take("+-−") { result = try finite(sign == "+" ? result + product() : result - product()) }
		return result
	}

	private mutating func product() throws -> Double {
		var result = try signed()
		while let sign = take("*×/÷") { result = try finite("*×".contains(sign) ? result * signed() : result / signed()) }
		return result
	}

	/// All nesting passes through here. The minus covers the whole power: -2^2 = -4.
	private mutating func signed() throws -> Double {
		depth += 1
		defer { depth -= 1 }
		guard depth <= Self.maxDepth else { throw Failure() }

		return take("-−") == nil ? try power() : try -signed()
	}

	private mutating func power() throws -> Double {
		var base = try operand()
		while take("%") != nil { base /= 100 }
		return take("^") == nil ? base : try finite(pow(base, signed()))
	}

	private mutating func operand() throws -> Double {
		guard take("(") != nil else { return try number() }

		let result = try sum()
		guard take(")") != nil else { throw Failure() }

		return result
	}

	private mutating func number() throws -> Double {
		skipSpaces()
		let start = index
		while index < characters.count, "0123456789.,".contains(characters[index]) { index += 1 }
		// Double refuses a second separator and a missing number.
		guard let number = Double(String(characters[start..<index]).replacingOccurrences(of: ",", with: ".")) else { throw Failure() }

		return try finite(number)
	}

	private mutating func take(_ options: String) -> Character? {
		skipSpaces()
		guard index < characters.count, options.contains(characters[index]) else { return nil }

		defer { index += 1 }
		return characters[index]
	}

	private mutating func skipSpaces() { while index < characters.count, characters[index].isWhitespace { index += 1 } }

	private func finite(_ value: Double) throws -> Double {
		guard value.isFinite else { throw Failure() }

		return value
	}
}
