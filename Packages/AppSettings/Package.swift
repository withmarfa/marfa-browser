// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "AppSettings",
    defaultLocalization: "en-GB",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "AppSettings", targets: ["AppSettings"])
    ],
    dependencies: [
        .package(path: "../BrowserCore"),
        .package(path: "../BrowserDesign"),
        .package(path: "../ItemLinks"),
        .package(path: "../TestSupport"),
    ],
    targets: [
        .target(
            name: "AppSettings",
            dependencies: [
                .product(name: "BrowserCore", package: "BrowserCore"),
                .product(name: "BrowserDesign", package: "BrowserDesign"),
                .product(name: "ItemLinks", package: "ItemLinks"),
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
            name: "AppSettingsTests",
            dependencies: [
                .product(name: "TestSupport", package: "TestSupport"),
                "AppSettings", .product(name: "BrowserCore", package: "BrowserCore"),
                .product(name: "BrowserDesign", package: "BrowserDesign"),
                .product(name: "ItemLinks", package: "ItemLinks"),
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
