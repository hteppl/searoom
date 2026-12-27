// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Searoom",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "Searoom"),
        .testTarget(name: "SearoomTests", dependencies: ["Searoom"]),
    ]
)
