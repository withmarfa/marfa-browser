// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "OwnerPages",
    defaultLocalization: "en",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "OwnerPages", targets: ["OwnerPages"])
    ],
    dependencies: [
        .package(url: "https://github.com/withmarfa/marfa-swift", exact: "0.0.134"),
        .package(path: "../BrowserCore"),
        .package(path: "../BrowserDesign"),
    ],
    targets: [
        .target(
            name: "OwnerPages",
            dependencies: [
                .product(name: "Marfa", package: "marfa-swift"), .product(name: "MarfaAPI", package: "marfa-swift"),
                .product(name: "MarfaIcons", package: "marfa-swift"),
                .product(name: "MarfaTypes", package: "marfa-swift"),
                .product(name: "BrowserCore", package: "BrowserCore"),
                .product(name: "BrowserDesign", package: "BrowserDesign"),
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
            name: "OwnerPagesTests",
            dependencies: [
                "OwnerPages", .product(name: "Marfa", package: "marfa-swift"),
                .product(name: "MarfaAPI", package: "marfa-swift"),
                .product(name: "MarfaIcons", package: "marfa-swift"),
                .product(name: "BrowserCore", package: "BrowserCore"),
                .product(name: "MarfaTesting", package: "marfa-swift"),
                .product(name: "MarfaTypes", package: "marfa-swift"),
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
