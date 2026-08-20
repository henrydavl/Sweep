// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Sweep",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SweepCore", targets: ["SweepCore"]),
        .executable(name: "sweep", targets: ["sweep"]),
        .executable(name: "SweepApp", targets: ["SweepApp"]),
    ],
    targets: [
        .target(name: "SweepCore"),
        .executableTarget(name: "sweep", dependencies: ["SweepCore"]),
        .executableTarget(name: "SweepApp", dependencies: ["SweepCore"]),
        .testTarget(name: "SweepCoreTests", dependencies: ["SweepCore"]),
    ]
)
