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
        .package(url: "https://github.com/withmarfa/marfa-swift", exact: "0.0.134"),
        .package(path: "../BrowserDesign"),
    ],
    targets: [
        .target(
            name: "Setup",
            dependencies: [
                .product(name: "Marfa", package: "marfa-swift"),
                .product(name: "MarfaInstall", package: "marfa-swift"),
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
                "Setup", .product(name: "Marfa", package: "marfa-swift"),
                .product(name: "MarfaInstall", package: "marfa-swift"),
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
