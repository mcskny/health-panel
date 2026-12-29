// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SaglikMenu",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "SaglikMenu",
            path: "Sources/SaglikMenu",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
