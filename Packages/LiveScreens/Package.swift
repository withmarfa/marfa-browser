// swift-tools-version: 6.4
import PackageDescription

// Tests only: draws the browser's real screens from a real test Marfa. It sits beside the feature packages because
// the screens come from BrowserShell and the data from MarfaConnection, and those two never depend on each other.
let package = Package(
    name: "LiveScreens",
    platforms: [.macOS(.v27)],
    dependencies: [
        .package(url: "https://github.com/withmarfa/marfa-swift", exact: "0.0.141"),
        .package(path: "../BrowserCore"),
        .package(path: "../BrowserDesign"),
        .package(path: "../BrowserShell"),
        .package(path: "../ItemEditor"),
        .package(path: "../MarfaConnection"),
        .package(path: "../TestSupport"),
    ],
    targets: [
        .testTarget(
            name: "LiveScreensTests",
            dependencies: [
                .product(name: "TestSupport", package: "TestSupport"),
                .product(name: "Marfa", package: "marfa-swift"),
                .product(name: "BrowserCore", package: "BrowserCore"),
                .product(name: "BrowserDesign", package: "BrowserDesign"),
                .product(name: "BrowserShell", package: "BrowserShell"),
                .product(name: "ItemEditor", package: "ItemEditor"),
                .product(name: "MarfaConnection", package: "MarfaConnection"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6), .treatAllWarnings(as: .error),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .enableUpcomingFeature("InferIsolatedConformances"),
                .enableUpcomingFeature("MemberImportVisibility"),
            ],
            linkerSettings: [.linkedFramework("AVKit")]
        )
    ]
)
