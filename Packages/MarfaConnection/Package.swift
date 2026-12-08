// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "MarfaConnection",
    defaultLocalization: "en",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "MarfaConnection", targets: ["MarfaConnection"])
    ],
    dependencies: [
        .package(url: "https://github.com/withmarfa/marfa-swift", revision: "71465c4a82a78ede3c5996c3c35f42d245bcfbe2"),
        .package(path: "../BrowserCore"),
    ],
    targets: [
        .target(
            name: "MarfaConnection",
            dependencies: [
                .product(name: "Marfa", package: "marfa-swift"), .product(name: "MarfaAPI", package: "marfa-swift"),
                .product(name: "BrowserCore", package: "BrowserCore"),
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
            name: "MarfaConnectionTests",
            dependencies: [
                "MarfaConnection", .product(name: "Marfa", package: "marfa-swift"),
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
