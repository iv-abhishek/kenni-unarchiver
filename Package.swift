// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "KenniUnarchiver",
    platforms: [.macOS(.v13)],
    targets: [
        // Extraction engine: plain Foundation, no UI.
        .target(name: "UnarchiverCore", path: "Sources/UnarchiverCore"),
        // The SwiftUI app.
        .executableTarget(
            name: "KenniUnarchiver",
            dependencies: ["UnarchiverCore"],
            path: "Sources/KenniUnarchiver"
        ),
        .testTarget(
            name: "UnarchiverCoreTests",
            dependencies: ["UnarchiverCore"],
            path: "Tests/UnarchiverCoreTests",
            resources: [.copy("Fixtures")]
        ),
    ]
)
