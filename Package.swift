// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "CleanCrumbs",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.11.1")
    ],
    targets: [
        .executableTarget(
            name: "CleanCrumbs",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")]
        ),
        .testTarget(name: "CleanCrumbsTests", dependencies: ["CleanCrumbs"])
    ]
)
