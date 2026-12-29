// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "StickyNotes",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(path: "Vendor/KeyboardShortcuts"),
        .package(path: "Vendor/swift-markdown")
    ],
    targets: [
        // All app code lives here so the test target can import it. The
        // executable is only the NSApplication bootstrap.
        .target(
            name: "StickyNotesKit",
            dependencies: [
                .product(name: "KeyboardShortcuts", package: "KeyboardShortcuts"),
                .product(name: "Markdown", package: "swift-markdown")
            ],
            path: "Sources/StickyNotesKit"
        ),
        .executableTarget(
            name: "StickyNotes",
            dependencies: ["StickyNotesKit"],
            path: "Sources/StickyNotes"
        ),
        .executableTarget(name: "ReminderChecks", dependencies: ["StickyNotesKit"], path: "Checks"),
    ]
)
