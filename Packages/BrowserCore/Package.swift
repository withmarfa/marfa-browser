// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "BrowserCore",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "BrowserCore", targets: ["BrowserCore"])
    ],
    dependencies: [
        .package(url: "https://github.com/withmarfa/marfa-swift", revision: "71465c4a82a78ede3c5996c3c35f42d245bcfbe2")
    ],
    targets: [
        .target(
            name: "BrowserCore",
            dependencies: [.product(name: "Marfa", package: "marfa-swift")],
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
