// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HealthPanel",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "HealthPanel",
            path: "Sources/HealthPanel",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
