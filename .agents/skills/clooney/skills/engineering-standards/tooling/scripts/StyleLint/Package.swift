// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "StyleLint",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "StyleLintCore", targets: ["StyleLintCore"]),
        .executable(name: "style-lint-syntax", targets: ["style-lint-syntax"]),
    ],
    dependencies: [.package(
        url: "https://github.com/swiftlang/swift-syntax.git",
        exact: "602.0.0",
    ), .package(
        url: "https://github.com/swiftlang/indexstore-db.git",
        revision: "cf29ef4e5e5243a3b6f518d72c6e527b5290375a",
    )],
    targets: [
        .target(
            name: "StyleLintCore",
            dependencies: [
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftParser", package: "swift-syntax"),
                .product(name: "IndexStoreDB", package: "indexstore-db"),
            ],
        ),
        .executableTarget(name: "style-lint-syntax", dependencies: ["StyleLintCore"]),
        .testTarget(name: "StyleLintCoreTests", dependencies: ["StyleLintCore"]),
    ],
)
