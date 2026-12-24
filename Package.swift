// swift-tools-version: 5.10
import PackageDescription

let package = Package(
	name: "MacTweaks",
	platforms: [.macOS(.v14)],
	targets: [
		.target(name: "CMultitouch"),
		.target(name: "MacTweaksCore"),
		.executableTarget(name: "MacTweaks", dependencies: ["CMultitouch", "MacTweaksCore"]),
		.testTarget(name: "MacTweaksCoreTests", dependencies: ["MacTweaksCore"]),
	],
	swiftLanguageVersions: [.v5]
)
