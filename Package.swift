// swift-tools-version: 6.2
import PackageDescription

let approachableConcurrency: [SwiftSetting] = [
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
]

let package = Package(name: "Wall", platforms: [.macOS(.v14)], targets: [
    // No UI: callers decide where this code runs.
    .target(name: "WallCore", swiftSettings: approachableConcurrency),
    .executableTarget(name: "wall", dependencies: ["WallCore"],
                      swiftSettings: approachableConcurrency + [.defaultIsolation(MainActor.self)]),
    .testTarget(name: "WallCoreTests", dependencies: ["WallCore"], swiftSettings: approachableConcurrency),
])
