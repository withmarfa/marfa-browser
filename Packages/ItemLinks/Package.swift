// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "ItemLinks",
    defaultLocalization: "en",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "ItemLinks", targets: ["ItemLinks"])
    ],
    dependencies: [
        .package(url: "https://github.com/withmarfa/marfa-swift", exact: "0.0.140"),
        .package(path: "../BrowserCore"),
        .package(path: "../TestSupport"),
    ],
    targets: [
        .target(
            name: "ItemLinks",
            dependencies: [
                .product(name: "Marfa", package: "marfa-swift"), .product(name: "BrowserCore", package: "BrowserCore"),
            ],
            resources: [.process("Resources")],
            swiftSettings: [
                .swiftLanguageMode(.v6), .treatAllWarnings(as: .error),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .enableUpcomingFeature("InferIsolatedConformances"),
                .enableUpcomingFeature("MemberImportVisibility"),
            ]
        ),
        .testTarget(
            name: "ItemLinksTests",
            dependencies: [
                .product(name: "TestSupport", package: "TestSupport"),
                "ItemLinks", .product(name: "Marfa", package: "marfa-swift"),
                .product(name: "BrowserCore", package: "BrowserCore"),
                .product(name: "MarfaTesting", package: "marfa-swift"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6), .treatAllWarnings(as: .error),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .enableUpcomingFeature("InferIsolatedConformances"),
                .enableUpcomingFeature("MemberImportVisibility"),
            ]
        ),
    ]
)
