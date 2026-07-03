// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "EiKana",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .executableTarget(
            name: "EiKana",
            path: "Sources/EiKana"
        )
    ]
)
