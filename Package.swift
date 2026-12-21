// swift-tools-version: 6.2
import PackageDescription

let approachableConcurrency: [SwiftSetting] = [
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
]

let package = Package(name: "Tenture", platforms: [.macOS(.v14)], targets: [
    // No UI: callers decide where this code runs.
    .target(name: "TentureCore", swiftSettings: approachableConcurrency),
    .executableTarget(name: "tenture", dependencies: ["TentureCore"],
                      swiftSettings: approachableConcurrency + [.defaultIsolation(MainActor.self)]),
    .testTarget(name: "TentureCoreTests", dependencies: ["TentureCore"], swiftSettings: approachableConcurrency),
])
