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
        .package(url: "https://github.com/withmarfa/marfa-swift", revision: "71465c4a82a78ede3c5996c3c35f42d245bcfbe2"),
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
