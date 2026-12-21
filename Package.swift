// swift-tools-version: 5.9
import PackageDescription

let package = Package(name: "Wall", platforms: [.macOS(.v14)], targets: [
    .executableTarget(name: "wall", path: "Sources")
])
