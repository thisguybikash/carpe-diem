// swift-tools-version: 6.0
import PackageDescription

let package = Package(
	name: "CarpeDiem",
	platforms: [.macOS(.v14)],
	products: [
		// The screen saver's executable. scripts/build.sh wraps it into Carpe Diem.saver.
		.library(name: "CarpeDiemSaver", type: .dynamic, targets: ["CarpeDiemSaver"]),
		// Dev host that loads the built Carpe Diem.saver in a window.
		.executable(name: "CarpeDiemPreview", targets: ["CarpeDiemPreview"]),
	],
	targets: [
		// Pure Foundation: age math, formatting, settings. Fully unit tested.
		.target(name: "CarpeDiemCore"),
		.target(
			name: "CarpeDiemSaver",
			dependencies: ["CarpeDiemCore"],
			linkerSettings: [
				.linkedFramework("ScreenSaver"),
				.linkedFramework("QuartzCore"),
				.linkedFramework("IOKit"),
			]
		),
		.executableTarget(
			name: "CarpeDiemPreview",
			linkerSettings: [.linkedFramework("ScreenSaver")]
		),
		.testTarget(name: "CarpeDiemCoreTests", dependencies: ["CarpeDiemCore"]),
	]
)
