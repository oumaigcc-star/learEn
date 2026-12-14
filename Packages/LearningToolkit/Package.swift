// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LearningToolkit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "LearningToolkit", type: .static, targets: ["LearningToolkit"]),
        // 只供既有命令行回归脚本链接；App 使用静态产物，避免动态框架漏嵌入。
        .library(name: "LearningToolkitHost", type: .dynamic, targets: ["LearningToolkit"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-collections.git", exact: "1.1.4"),
        .package(url: "https://github.com/apple/swift-algorithms.git", exact: "1.2.1"),
        .package(url: "https://github.com/apple/swift-async-algorithms.git", exact: "1.0.4"),
        .package(url: "https://github.com/swiftlang/swift-markdown.git", exact: "0.6.0")
    ],
    targets: [
        .target(name: "LearningToolkit", dependencies: [
            .product(name: "OrderedCollections", package: "swift-collections"),
            .product(name: "HeapModule", package: "swift-collections"),
            .product(name: "Algorithms", package: "swift-algorithms"),
            .product(name: "AsyncAlgorithms", package: "swift-async-algorithms"),
            .product(name: "Markdown", package: "swift-markdown")
        ]),
        // Swift Testing 随工具链提供，不重复添加 Git 依赖。
        .testTarget(name: "LearningToolkitTests", dependencies: ["LearningToolkit"])
    ]
)
