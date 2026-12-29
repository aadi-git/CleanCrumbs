// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "CleanCrumbs",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "CleanCrumbs"),
        .testTarget(name: "CleanCrumbsTests", dependencies: ["CleanCrumbs"])
    ]
)
