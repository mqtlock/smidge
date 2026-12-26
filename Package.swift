// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Isle",
    platforms: [.macOS("27.0")],
    targets: [
        .executableTarget(name: "Isle", swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(name: "IsleTests", dependencies: ["Isle"], swiftSettings: [.defaultIsolation(MainActor.self)]),
    ]
)
