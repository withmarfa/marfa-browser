// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Setup",
    defaultLocalization: "en",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "Setup", targets: ["Setup"])
    ],
    dependencies: [
        .package(url: "https://github.com/withmarfa/marfa-swift", exact: "0.0.170"),
        .package(url: "https://github.com/withmarfa/apple-bridge", exact: "0.0.7"),
        .package(path: "../BrowserCore"),
        .package(path: "../BrowserDesign"),
        .package(path: "../TestSupport"),
    ],
    targets: [
        .target(
            name: "Setup",
            dependencies: [
                .product(name: "Marfa", package: "marfa-swift"),
                .product(name: "MarfaAPI", package: "marfa-swift"),
                .product(name: "MarfaInstall", package: "marfa-swift"),
                .product(name: "AppleBridgeControl", package: "apple-bridge"),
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
            name: "SetupTests",
            dependencies: [
                .product(name: "TestSupport", package: "TestSupport"),
                "Setup", .product(name: "Marfa", package: "marfa-swift"),
                .product(name: "MarfaAPI", package: "marfa-swift"),
                .product(name: "MarfaInstall", package: "marfa-swift"),
                .product(name: "MarfaTesting", package: "marfa-swift"),
                .product(name: "AppleBridgeControl", package: "apple-bridge"),
                .product(name: "BrowserCore", package: "BrowserCore"),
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
