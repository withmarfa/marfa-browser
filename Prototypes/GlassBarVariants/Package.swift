// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "GlassBarVariants",
    defaultLocalization: "en",
    platforms: [.macOS(.v27)],
    dependencies: [.package(path: "../../Packages/BrowserDesign")],
    targets: [
        .executableTarget(
            name: "GlassBarVariants",
            dependencies: [.product(name: "BrowserDesign", package: "BrowserDesign")],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .enableUpcomingFeature("InferIsolatedConformances"),
                .enableUpcomingFeature("MemberImportVisibility"),
            ]
        )
    ]
)
