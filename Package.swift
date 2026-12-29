// swift-tools-version:5.9
import PackageDescription
import Foundation

let sdk = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent(".sparkle").path
let framework: [SwiftSetting] = [.unsafeFlags(["-F", sdk])]
let linkage: [LinkerSetting] = [
    .linkedFramework("Sparkle"),
    .unsafeFlags(["-F", sdk, "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
    .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", sdk], .when(configuration: .debug))
]
let package = Package(
    name: "StickyNotes",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(path: "Vendor/KeyboardShortcuts"),
        .package(path: "Vendor/swift-markdown")
    ],
    targets: [
        .target(
            name: "StickyNotesKit",
            dependencies: [
                .product(name: "KeyboardShortcuts", package: "KeyboardShortcuts"),
                .product(name: "Markdown", package: "swift-markdown")
            ],
            path: "Sources/StickyNotesKit", swiftSettings: framework
        ),
        .executableTarget(
            name: "StickyNotes", dependencies: ["StickyNotesKit"],
            path: "Sources/StickyNotes", swiftSettings: framework, linkerSettings: linkage
        ),
        .executableTarget(
            name: "ReminderChecks", dependencies: ["StickyNotesKit"],
            path: "Checks", swiftSettings: framework, linkerSettings: linkage
        )
    ]
)
