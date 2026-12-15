// swift-tools-version:6.0
import PackageDescription

// 単押し判定と入力ソース切り替えのテスト用。`swift test` で実行する。
// アプリ本体は Xcode プロジェクト(project.yml → Eikana.xcodeproj)でビルドする。
let package = Package(
    name: "EiKana",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        // CGEvent に依存しない純粋な単押し判定ロジック
        .target(
            name: "EiKanaCore",
            path: "Sources/EiKanaCore"
        ),
        .target(
            name: "InputSources",
            dependencies: ["EiKanaCore"],
            path: "Sources/EiKana/InputSources"
        ),
        .testTarget(
            name: "InputSourcesTests",
            dependencies: ["InputSources"]
        ),
        .testTarget(
            name: "EiKanaCoreTests",
            dependencies: ["EiKanaCore"],
            path: "Tests/EiKanaCoreTests"
        ),
    ]
)
