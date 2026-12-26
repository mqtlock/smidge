// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Smidge",
    platforms: [.macOS("27.0")],
    targets: [
        .executableTarget(name: "Smidge", swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(name: "SmidgeTests", dependencies: ["Smidge"], swiftSettings: [.defaultIsolation(MainActor.self)]),
    ]
)
