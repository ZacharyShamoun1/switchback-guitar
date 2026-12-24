// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SwitchbackCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "SwitchbackCore", targets: ["SwitchbackCore"])],
    targets: [
        // Audio code is far too slow without optimization, even while testing.
        .target(name: "SwitchbackCore", swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]),
        .testTarget(name: "SwitchbackCoreTests", dependencies: ["SwitchbackCore"]),
    ]
)
