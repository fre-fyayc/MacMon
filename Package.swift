// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MacMon",
    platforms: [.macOS(.v26)],
    targets: [
        // Rules and data logic with no SwiftUI, so tests run without the app.
        .target(name: "MacMonKit"),
        .executableTarget(
            name: "MacMon",
            dependencies: ["MacMonKit"],
            // App code runs on the main thread unless you say otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "MacMonKitTests", dependencies: ["MacMonKit"]),
    ]
)
