// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "BrowserShell",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "BrowserShell", targets: ["BrowserShell"])
    ],
    dependencies: [
        .package(url: "https://github.com/withmarfa/marfa-swift", exact: "0.0.126"),
        .package(path: "../BrowserCore"),
        .package(path: "../BrowserDesign"),
    ],
    targets: [
        .target(
            name: "BrowserShell",
            dependencies: [
                .product(name: "Marfa", package: "marfa-swift"), .product(name: "MarfaIcons", package: "marfa-swift"),
                .product(name: "MarfaBrandIcons", package: "marfa-swift"),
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
            name: "BrowserShellTests",
            dependencies: [
                "BrowserShell", .product(name: "Marfa", package: "marfa-swift"),
                .product(name: "MarfaIcons", package: "marfa-swift"),
                .product(name: "MarfaBrandIcons", package: "marfa-swift"),
                .product(name: "BrowserCore", package: "BrowserCore"),
                .product(name: "BrowserDesign", package: "BrowserDesign"),
                .product(name: "MarfaTesting", package: "marfa-swift"),
                .product(name: "BrowserDesign", package: "BrowserDesign"),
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
