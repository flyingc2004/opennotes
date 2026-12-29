// swift-tools-version:6.1
// KeyboardShortcuts 2.4.0 (sindresorhus/KeyboardShortcuts @ 1aef855) with a macOS 14 target and one
// change: Utilities.swift loads strings from Bundle.keyboardShortcuts, which
// finds the resource bundle in the app's Contents/Resources.
import PackageDescription

let package = Package(
	name: "KeyboardShortcuts",
	defaultLocalization: "en",
	platforms: [
		.macOS(.v14)
	],
	products: [
		.library(
			name: "KeyboardShortcuts",
			targets: [
				"KeyboardShortcuts"
			]
		)
	],
	targets: [
		.target(
			name: "KeyboardShortcuts",
			exclude: ["Recorder.swift", "ViewModifiers.swift"],
            swiftSettings: [
				.swiftLanguageMode(.v5)
			]
		)
	]
)
