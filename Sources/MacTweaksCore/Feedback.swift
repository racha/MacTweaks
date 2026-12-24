/// How hard the trackpad's motor hits, softest first. IDs from the motor's own table, which is the same on every revision.
public enum Actuation: Int32, CaseIterable {
	case soft = 15 // only a low tone
	case weak = 3
	case clear = 4
	case strong = 6

	/// `strength` rungs stronger, or weaker when negative, as far as the motor goes.
	public func adjusted(by strength: Int) -> Actuation {
		let rungs = Self.allCases
		return rungs[min(max(rungs.firstIndex(of: self)! + strength, 0), rungs.count - 1)]
	}
}

public enum VolumeChange {
	case level // set directly, which macOS never makes a sound for
	case keys // posted volume keys, which macOS may play its own sound for

	/// `level` is nil when the output doesn't tell.
	public func needsSound(level: Double?, isMuted: Bool, macPlaysSound: Bool) -> Bool {
		level != 0 && !isMuted && !(self == .keys && macPlaysSound)
	}
}
