import AppKit

/// Moves the playback position. Main thread only.
// ponytail: Music and Spotify only, because now-playing access needs an Apple entitlement since macOS 15.4. Upgrade: an entitled MediaRemote helper.
final class Seek {
	static let players = ["com.apple.Music", "com.spotify.client"]

	private static let secondsPerStep = 5

	private var pendingSeconds = 0
	private var isRunning = false

	func step(direction: Int) {
		pendingSeconds += direction * Self.secondsPerStep
		runPending()
	}

	// Steps that arrive while a script runs are added up, so a fast slide never queues a pile of scripts.
	private func runPending() {
		guard !isRunning, pendingSeconds != 0 else { return }

		let seconds = pendingSeconds
		pendingSeconds = 0
		let running = Self.players.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
		isRunning = true
		seek(by: seconds, in: running, onlyIfPlaying: running.count > 1) { [weak self] succeeded in
			if !succeeded { beep() }
			self?.isRunning = false
			self?.runPending()
		}
	}

	private func seek(by seconds: Int, in players: [String], onlyIfPlaying: Bool, completion: @escaping (Bool) -> Void) {
		guard let player = players.first else { return completion(false) }

		let arguments = ["-e", Self.script(for: player), "--", String(seconds), onlyIfPlaying ? "playing" : "any"]
		Tool.run("/usr/bin/osascript", arguments) { succeeded in
			if succeeded { return completion(true) }

			self.seek(by: seconds, in: Array(players.dropFirst()), onlyIfPlaying: onlyIfPlaying, completion: completion)
		}
	}

	/// The running check inside the script keeps `tell` from launching a player that quit a moment ago.
	static func script(for player: String) -> String {
		"""
		on run argv
			if application id "\(player)" is not running then error "Not running"
			tell application id "\(player)"
				if item 2 of argv is "playing" and player state is not playing then error "Not playing"
				set target to player position + ((item 1 of argv) as integer)
				if target < 0 then set target to 0
				set player position to target
			end tell
		end run
		"""
	}
}
