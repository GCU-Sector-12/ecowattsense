// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EcoWattSenseMac",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "EcoWattSenseCore", targets: ["EcoWattSenseCore"]),
        .executable(name: "ewsprobe", targets: ["ewsprobe"]),
    ],
    targets: [
        .target(name: "EcoWattSenseCore"),
        .executableTarget(name: "ewsprobe", dependencies: ["EcoWattSenseCore"]),
        .testTarget(
            name: "EcoWattSenseCoreTests",
            dependencies: ["EcoWattSenseCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
