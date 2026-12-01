// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SpotlightBeGone",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "SpotlightBeGone", targets: ["SpotlightBeGone"])],
    targets: [
        .target(name: "SpotlightCore"),
        .executableTarget(name: "SpotlightBeGone", dependencies: ["SpotlightCore"]),
        .testTarget(name: "SpotlightCoreTests", dependencies: ["SpotlightCore"])
    ]
)
