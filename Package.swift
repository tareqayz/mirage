// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Mirage",
    platforms: [.macOS("27.0")],
    targets: [
        .executableTarget(name: "Mirage", swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(name: "MirageTests", dependencies: ["Mirage"], swiftSettings: [.defaultIsolation(MainActor.self)]),
    ]
)
