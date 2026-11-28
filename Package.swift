// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "PrismLauncher",
    platforms: [.macOS(.v14)],
    products: [.library(name: "PrismCore", targets: ["PrismCore"])],
    targets: [
        .target(name: "PrismCore"),
        .testTarget(name: "PrismCoreTests", dependencies: ["PrismCore"])
    ]
)
