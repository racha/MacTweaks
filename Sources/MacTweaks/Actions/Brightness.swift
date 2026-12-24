import CoreGraphics
import Foundation

private let readBackTolerance = 0.05

/// Display brightness through the private DisplayServices framework.
enum Brightness {
	private typealias CanChange = @convention(c) (CGDirectDisplayID) -> Bool
	private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
	private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32

	private static let maxDisplays: UInt32 = 16
	private static let functions: (canChange: CanChange, get: Get, set: Set)? = {
		let library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
		guard let library, let canChange = dlsym(library, "DisplayServicesCanChangeBrightness"),
			let get = dlsym(library, "DisplayServicesGetBrightness"), let set = dlsym(library, "DisplayServicesSetBrightness")
		else { return nil }

		return (unsafeBitCast(canChange, to: CanChange.self), unsafeBitCast(get, to: Get.self), unsafeBitCast(set, to: Set.self))
	}()

	static func level() -> Double? {
		guard let functions, let display = display() else { return nil }

		var level: Float = 0
		return functions.get(display, &level) == 0 ? Double(level) : nil
	}

	/// False when the display did not take the level.
	static func set(_ level: Double) -> Bool {
		guard let functions, let display = display(), functions.set(display, Float(level)) == 0, let now = self.level() else { return false }

		return abs(now - level) <= readBackTolerance
	}

	private static func display() -> CGDirectDisplayID? {
		var displays = [CGDirectDisplayID](repeating: 0, count: Int(maxDisplays))
		var count: UInt32 = 0
		guard let functions, CGGetActiveDisplayList(maxDisplays, &displays, &count) == .success else { return nil }

		let builtIn = displays.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
		return [builtIn, CGMainDisplayID()].compactMap { $0 }.first(where: functions.canChange)
	}
}

@objc private protocol KeyboardBacklight {
	@objc(copyKeyboardBacklightIDs) func copyIDs() -> Unmanaged<NSArray>?
	@objc(brightnessForKeyboard:) func brightness(forKeyboard id: UInt64) -> Float
	@objc(setBrightness:forKeyboard:) func setBrightness(_ level: Float, forKeyboard id: UInt64) -> Bool
}

/// Keyboard backlight through the private CoreBrightness framework.
enum KeyboardBrightness {
	private static let selectors = ["copyKeyboardBacklightIDs", "brightnessForKeyboard:", "setBrightness:forKeyboard:"]
	private static let client: KeyboardBacklight? = {
		dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY)
		guard let type = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else { return nil }

		let client = type.init()
		guard selectors.allSatisfy({ client.responds(to: NSSelectorFromString($0)) }) else { return nil }

		return unsafeBitCast(client, to: KeyboardBacklight.self)
	}()

	static func level() -> Double? {
		guard let client, let id = keyboardID(client) else { return nil }

		return Double(client.brightness(forKeyboard: id))
	}

	/// False when the keyboard did not take the level.
	static func set(_ level: Double) -> Bool {
		guard let client, let id = keyboardID(client), client.setBrightness(Float(level), forKeyboard: id) else { return false }

		return abs(Double(client.brightness(forKeyboard: id)) - level) <= readBackTolerance
	}

	// Ids differ per Mac, and a Mac without a lit keyboard has none.
	private static func keyboardID(_ client: KeyboardBacklight) -> UInt64? {
		(client.copyIDs()?.takeRetainedValue().firstObject as? NSNumber)?.uint64Value
	}
}
