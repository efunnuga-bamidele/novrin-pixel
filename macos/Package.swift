// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "novrin-pixel",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../../novrin-kit")],
    targets: [
        // Without optimising, work on a million dots in a debug build would take fifty times as long
        .target(name: "PixelCore", swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]),
        .executableTarget(name: "NovrinPixel", dependencies: [
            "PixelCore", .product(name: "NovrinKit", package: "novrin-kit"), .product(name: "NovrinUI", package: "novrin-kit"),
        ], swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]),
        .testTarget(name: "PixelCoreTests", dependencies: ["PixelCore"], swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]),
        .testTarget(name: "NovrinPixelTests", dependencies: ["NovrinPixel"]),
    ],
    swiftLanguageModes: [.v6]
)
