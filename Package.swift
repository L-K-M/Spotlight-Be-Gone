// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SpotlightBeGone",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "SpotlightBeGone", targets: ["SpotlightBeGone"]),
        .executable(name: "SpotlightAuthorization", targets: ["SpotlightAuthorization"])
    ],
    targets: [
        .target(name: "SpotlightCore"),
        .executableTarget(name: "SpotlightAuthorization"),
        .executableTarget(name: "SpotlightBeGone", dependencies: ["SpotlightCore"]),
        .testTarget(name: "SpotlightCoreTests", dependencies: ["SpotlightCore"])
    ]
)
