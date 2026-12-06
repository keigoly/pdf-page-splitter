// swift-tools-version: 5.10
// PDF ページ分割 (macOS 版)。Command Line Tools だけでビルドできる (Xcode は不要): scripts/build.sh が `swift build` を回し、
// できた実行ファイルを "build/PDF Page Splitter.app" に入れる。
import PackageDescription

let package = Package(
    name: "PdfPageSplitter",
    platforms: [.macOS("14.0")],
    products: [
        .executable(name: "pdf-page-splitter", targets: ["PdfPageSplitter"]),
        .executable(name: "pdf-split-tests", targets: ["PdfSplitTests"]),
    ],
    targets: [
        // 分割・ログ・自己テスト (画面を持たない)
        .target(name: "PdfSplitCore", path: "Sources/PdfSplitCore"),
        // 画面 (AppKit) と起動の振り分け
        .executableTarget(name: "PdfPageSplitter", dependencies: ["PdfSplitCore"], path: "Sources/PdfPageSplitter"),
        // 分割のテスト (終了コード 0 = 全部通過)。XCTest は Command Line Tools だけでは使えないので、実行ファイルにしてある
        .executableTarget(name: "PdfSplitTests", dependencies: ["PdfSplitCore"], path: "Sources/PdfSplitTests"),
    ]
)
