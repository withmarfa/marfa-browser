// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "BrowserDesign",
    defaultLocalization: "en",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "BrowserDesign", targets: ["BrowserDesign"])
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
            dependencies: ["BrowserDesign"],
            swiftSettings: [
                .swiftLanguageMode(.v6), .treatAllWarnings(as: .error),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .enableUpcomingFeature("InferIsolatedConformances"),
                .enableUpcomingFeature("MemberImportVisibility"),
            ]
        ),
    ]
)
