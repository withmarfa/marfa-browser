// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "BrowserCore",
    defaultLocalization: "en",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "BrowserCore", targets: ["BrowserCore"])
    ],
    dependencies: [
        .package(url: "https://github.com/withmarfa/marfa-swift", exact: "0.0.136"),
        .package(path: "../TestSupport"),
    ],
    targets: [
        .target(
            name: "BrowserCore",
            dependencies: [.product(name: "Marfa", package: "marfa-swift")],
            resources: [.process("Resources")],
            swiftSettings: [
                .swiftLanguageMode(.v6), .treatAllWarnings(as: .error),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .enableUpcomingFeature("InferIsolatedConformances"),
                .enableUpcomingFeature("MemberImportVisibility"),
            ]
        ),
        .testTarget(
            name: "BrowserCoreTests",
            dependencies: [
                .product(name: "TestSupport", package: "TestSupport"),
                "BrowserCore", .product(name: "Marfa", package: "marfa-swift"),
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
