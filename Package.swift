// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "EiKana",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        // CGEvent に依存しない純粋な単押し判定ロジック(ユニットテスト対象)
        .target(
            name: "EiKanaCore",
            path: "Sources/EiKanaCore"
        ),
        .executableTarget(
            name: "EiKana",
            dependencies: ["EiKanaCore"],
            path: "Sources/EiKana"
        ),
        .testTarget(
            name: "EiKanaCoreTests",
            dependencies: ["EiKanaCore"],
            path: "Tests/EiKanaCoreTests"
        ),
    ]
)
