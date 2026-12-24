import AppKit

if let index = CommandLine.arguments.firstIndex(of: "--probe") { Probe.run(outputPath: CommandLine.arguments.dropFirst(index + 1).first) }
if let index = CommandLine.arguments.firstIndex(of: "--ui-gallery") { MainActor.assumeIsolated { UIGallery.run(outputPath: CommandLine.arguments.dropFirst(index + 1).first) } }
if CommandLine.arguments.contains("--selftest-actions") { ActionSelfTest.run() }
if CommandLine.arguments.contains("--simulate") { MainActor.assumeIsolated { Simulator.run() } }

let delegate = MainActor.assumeIsolated { AppDelegate() }
NSApplication.shared.delegate = delegate
NSApplication.shared.run()
