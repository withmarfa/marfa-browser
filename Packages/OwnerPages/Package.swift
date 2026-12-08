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
        .package(url: "https://github.com/withmarfa/marfa-swift", revision: "71465c4a82a78ede3c5996c3c35f42d245bcfbe2"),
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
