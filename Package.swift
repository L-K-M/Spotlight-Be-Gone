// swift-tools-version: 5.9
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
    ]
)
