// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "BrowserDesign",
    defaultLocalization: "en",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "BrowserDesign", targets: ["BrowserDesign"])
    ],
    dependencies: [
        .package(path: "../TestSupport")
    ],
    targets: [
        .target(
            name: "BrowserDesign",
            resources: [.process("Resources")],
            swiftSettings: [
                .swiftLanguageMode(.v6), .treatAllWarnings(as: .error),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .enableUpcomingFeature("InferIsolatedConformances"),
                .enableUpcomingFeature("MemberImportVisibility"),
            ]
        ),
        .testTarget(
            name: "BrowserDesignTests",
            dependencies: [
                "BrowserDesign", .product(name: "TestSupport", package: "TestSupport"),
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
