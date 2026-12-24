import CoreGraphics
import MacTweaksCore

/// Holds the pointer still by detaching the mouse from it.
final class PointerFreezer: PointerControlling {
	private(set) var isFrozen = false

	/// Attaches the mouse, in case an earlier run crashed while it was detached.
	init() { CGAssociateMouseAndMouseCursorPosition(1) }

	func setFrozen(_ frozen: Bool) {
		guard frozen != isFrozen else { return }

		isFrozen = frozen
		CGAssociateMouseAndMouseCursorPosition(frozen ? 0 : 1)
	}
}
