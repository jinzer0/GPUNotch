// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "GPUNotch",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "GPUNotch", targets: ["GPUNotchApp"]),
    ],
    targets: [
        .target(name: "GPUNotchCore"),
        .executableTarget(name: "GPUNotchApp", dependencies: ["GPUNotchCore"]),
        .testTarget(name: "GPUNotchCoreTests", dependencies: ["GPUNotchCore"]),
        .testTarget(name: "GPUNotchAppTests", dependencies: ["GPUNotchApp", "GPUNotchCore"]),
    ]
)
