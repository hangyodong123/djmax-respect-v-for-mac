// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DJMAXMac",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "DJMAXCore", targets: ["DJMAXCore"]),
        .executable(name: "djmax-cli", targets: ["DJMAXCLI"]),
        .executable(name: "DJMAXLauncher", targets: ["DJMAXLauncher"])
    ],
    targets: [
        .target(
            name: "DJMAXCore",
            linkerSettings: [
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("Carbon"),
                .linkedFramework("AppKit")
            ]
        ),
        .executableTarget(
            name: "DJMAXCLI",
            dependencies: ["DJMAXCore"]
        ),
        .executableTarget(
            name: "DJMAXLauncher",
            dependencies: ["DJMAXCore"]
        ),
        .testTarget(
            name: "DJMAXCoreTests",
            dependencies: ["DJMAXCore"]
        )
    ]
)
