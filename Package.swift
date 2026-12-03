// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SpotlightBeGone",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "SpotlightBeGone", targets: ["SpotlightBeGone"]),
        .executable(name: "SpotlightAuthorization", targets: ["SpotlightAuthorization"]),
        .executable(name: "SpotlightDriveMonitor", targets: ["SpotlightDriveMonitor"])
    ],
    targets: [
        .target(name: "SpotlightCore"),
        .executableTarget(name: "SpotlightAuthorization"),
        .executableTarget(name: "SpotlightDriveMonitor", dependencies: ["SpotlightCore"]),
        .executableTarget(name: "SpotlightBeGone", dependencies: ["SpotlightCore"]),
        .testTarget(name: "SpotlightCoreTests", dependencies: ["SpotlightCore"]),
        .testTarget(name: "SpotlightBeGoneTests", dependencies: ["SpotlightBeGone", "SpotlightCore"])
    ],
    // Swift 6 language mode: data-race safety is a compile-time error for every target.
    swiftLanguageModes: [.v6]
)
