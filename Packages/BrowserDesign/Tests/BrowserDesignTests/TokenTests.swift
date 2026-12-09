import AppKit
import SwiftUI
import Testing

@testable import BrowserDesign

@Suite struct TokenTests {
    @Test func everyColorTokenIsInTheCatalog() {
        for asset in ColorAsset.allCases {
            #expect(
                NSColor(named: asset.rawValue, bundle: DesignResources.bundle) != nil,
                "\(asset.rawValue) has no color set")
        }
    }

    @Test func aColorTokenChangesWithTheAppearance() throws {
        let desk = try #require(NSColor(named: ColorAsset.desk.rawValue, bundle: DesignResources.bundle))
        let light = try #require(resolved(desk, in: .aqua))
        let dark = try #require(resolved(desk, in: .darkAqua))
        #expect(light.redComponent > 0.8)
        #expect(dark.redComponent < 0.2)
    }

    @Test func aTextStyleSetsItsLineHeightOnlyWhereTheSystemsIsNotTheDesigns() {
        for style in TextStyle.allCases {
            #expect((style.lineHeight != nil) == (style == .reading))
        }
        #expect(TextStyle.reading.lineHeight == .exact(points: 24))
    }

    @Test func aShadowIsStrongerInDarkAndItsRingTurnsWhite() {
        #expect(ShadowToken.float.strength(in: .light).shadow == 0.18)
        #expect(ShadowToken.float.strength(in: .dark).shadow == 0.5)
        #expect(ShadowToken.float.ringColor(in: .dark) == Color.white.opacity(0.18))
        #expect(ShadowToken.tip.ringColor(in: .dark) == Color.black.opacity(0.2))
    }

    @Test func aPartMovesEightTowardItsEdge() {
        #expect(Motion.offset(from: .bottom) == CGSize(width: 0, height: 8))
        #expect(Motion.offset(from: .top) == CGSize(width: 0, height: -8))
        #expect(Motion.offset(from: .trailing) == CGSize(width: 8, height: 0))
    }

    @Test func reduceMotionChangesTheLayoutAtOnce() {
        #expect(Motion.animation(reduceMotion: true) == nil)
        #expect(Motion.animation(reduceMotion: false) == Motion.animation)
        #expect(Motion.fade(reduceMotion: true) == nil)
        #expect(Motion.fade(reduceMotion: false) == .easeOut(duration: 0.12))
    }

    @Test func aSheetsCornerFollowsTheWindowsButNeverFallsUnderASurface() {
        #expect(Radius.sheet == max(Radius.windowCorner - Spacing.sheetInset, Radius.surface))
        #expect(Radius.sheet >= Radius.surface)
    }

    /// A color set's high-contrast values are read from the catalog's source, because the system applies them only
    /// when the person turns Increase Contrast on, which an off-screen run cannot do.
    @Test(arguments: [false, true])
    func increaseContrastMeetsTheRatiosOnTheSheet(dark: Bool) throws {
        let sheet = try Self.value(.sheet, dark: dark, high: false)
        func ratio(_ asset: ColorAsset) throws -> Double {
            let color = try Self.value(asset, dark: dark, high: true)
            return Self.contrast(Self.over(color, sheet), sheet)
        }
        #expect(try ratio(.lineStrong) >= 3)
        #expect(try ratio(.textSecondary) >= 7)
        #expect(try ratio(.textTertiary) >= 4.5)
    }

    @Test(arguments: [
        ColorAsset.line, .lineStrong, .controlFill, .controlFillStrong, .hover, .current, .textSecondary,
        .textTertiary, .destructive, .star, .attention, .mark, .typeGold, .typeClay, .typeLeaf, .typeTeal,
        .typeSky, .typeViolet, .typePink, .typeSlate,
    ])
    func increaseContrastGivesEachColorItsOwnValues(asset: ColorAsset) throws {
        for dark in [false, true] {
            #expect(try Self.value(asset, dark: dark, high: true) != Self.value(asset, dark: dark, high: false))
        }
    }

    /// What a color is drawn on: a plain surface, or the fill of the chosen row over one.
    private enum Ground: String, CaseIterable {
        case sheet, panel, desk, chosenSheet, chosenPanel
    }

    private struct Floor {
        let asset: ColorAsset
        let grounds: [Ground]
        /// The WCAG 2 ratio the pair must reach: 4.5 for text, 3 for a meaningful icon.
        let ratio: Double
        /// Whether it holds at rest, with Increase Contrast, or both.
        let rest: Bool
        let high: Bool
    }

    private static let typeColors: [ColorAsset] = [
        .typeGold, .typeClay, .typeLeaf, .typeTeal, .typeSky, .typeViolet, .typePink, .typeSlate,
    ]

    /// Each state color against what it is drawn on, so a new value cannot fall below its floor.
    ///
    /// The chosen row is the `Current` fill over the surface, so Increase Contrast's stronger fill is held to the same
    /// floor.
    private static let floors: [Floor] =
        [
            Floor(
                asset: .destructive, grounds: [.sheet, .panel, .chosenSheet, .chosenPanel], ratio: 4.5, rest: true,
                high: true),
            Floor(asset: .destructive, grounds: [.sheet, .panel], ratio: 7, rest: false, high: true),
            Floor(asset: .star, grounds: [.sheet, .chosenSheet], ratio: 3, rest: true, high: true),
            Floor(
                asset: .star, grounds: [.sheet, .panel, .chosenSheet, .chosenPanel], ratio: 4.5, rest: false, high: true
            ),
            Floor(asset: .attention, grounds: [.sheet, .panel, .desk], ratio: 3, rest: true, high: true),
            Floor(asset: .attention, grounds: [.sheet, .panel, .desk], ratio: 4.5, rest: false, high: true),
            Floor(asset: .mark, grounds: [.sheet, .desk], ratio: 4.5, rest: false, high: true),
        ]
        + typeColors.flatMap { asset in
            [
                Floor(asset: asset, grounds: [.chosenSheet, .chosenPanel], ratio: 3, rest: true, high: true),
                Floor(asset: asset, grounds: [.chosenSheet, .chosenPanel], ratio: 4.5, rest: false, high: true),
            ]
        }

    @Test(arguments: [false, true], [false, true])
    func eachStateColorHoldsItsContrastOnWhatItIsDrawnOn(dark: Bool, high: Bool) throws {
        for floor in Self.floors where high ? floor.high : floor.rest {
            let color = try Self.value(floor.asset, dark: dark, high: high)
            for ground in floor.grounds {
                let surface = try Self.surface(ground, dark: dark, high: high)
                let ratio = Self.contrast(Self.over(color, surface), surface)
                #expect(
                    ratio >= floor.ratio,
                    "\(floor.asset.rawValue) on \(ground.rawValue), \(dark ? "dark" : "light")\(high ? ", Increase Contrast" : ""): \(ratio) is under \(floor.ratio)"
                )
            }
        }
    }

    private static func surface(_ ground: Ground, dark: Bool, high: Bool) throws -> Value {
        let sheet = try value(.sheet, dark: dark, high: false)
        let panel = try value(.panel, dark: dark, high: false)
        let current = try value(.current, dark: dark, high: high)
        switch ground {
        case .sheet: return sheet
        case .panel: return panel
        case .desk: return try value(.desk, dark: dark, high: false)
        case .chosenSheet: return over(current, sheet)
        case .chosenPanel: return over(current, panel)
        }
    }

    private struct Value: Equatable {
        var red, green, blue, alpha: Double
    }

    private static func value(_ asset: ColorAsset, dark: Bool, high: Bool) throws -> Value {
        let catalog = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources/BrowserDesign/Resources/Colors.xcassets/\(asset.rawValue).colorset/Contents.json")
        let json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: catalog)) as? [String: Any])
        let colors = try #require(json["colors"] as? [[String: Any]])
        let entry = try #require(
            colors.first { entry in
                let appearances = (entry["appearances"] as? [[String: String]]) ?? []
                return appearances.contains { $0["appearance"] == "luminosity" } == dark
                    && appearances.contains { $0["appearance"] == "contrast" } == high
            })
        let components = try #require((entry["color"] as? [String: Any])?["components"] as? [String: String])
        func number(_ key: String) throws -> Double {
            let text = try #require(components[key])
            return try #require(
                text.hasPrefix("0x") ? Int(text.dropFirst(2), radix: 16).map { Double($0) / 255 } : Double(text))
        }
        return Value(
            red: try number("red"), green: try number("green"), blue: try number("blue"), alpha: try number("alpha"))
    }

    private static func over(_ color: Value, _ ground: Value) -> Value {
        let a = color.alpha
        return Value(
            red: color.red * a + ground.red * (1 - a), green: color.green * a + ground.green * (1 - a),
            blue: color.blue * a + ground.blue * (1 - a), alpha: 1)
    }

    private static func luminance(_ color: Value) -> Double {
        func linear(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(color.red) + 0.7152 * linear(color.green) + 0.0722 * linear(color.blue)
    }

    private static func contrast(_ a: Value, _ b: Value) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    private func resolved(_ color: NSColor, in appearance: NSAppearance.Name) -> NSColor? {
        var result: NSColor?
        NSAppearance(named: appearance)?.performAsCurrentDrawingAppearance {
            result = color.usingColorSpace(.sRGB)
        }
        return result
    }
}
