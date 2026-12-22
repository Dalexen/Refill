// swift-tools-version:5.9
import PackageDescription

// RefillCore holds everything that can be tested without a window server:
// finding Claude Code, running it, and decoding its report.
// Refill is the AppKit/SwiftUI menu bar app on top of it.
let package = Package(
    name: "Refill",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "RefillCore"),
        .executableTarget(name: "Refill", dependencies: ["RefillCore"]),
        .testTarget(
            name: "RefillCoreTests",
            dependencies: ["RefillCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
