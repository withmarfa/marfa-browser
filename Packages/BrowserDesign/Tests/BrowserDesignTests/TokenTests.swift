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
    }

    @Test func aSheetsCornerFollowsTheWindowsButNeverFallsUnderASurface() {
        #expect(Radius.sheet == max(Radius.windowCorner - Spacing.sheetInset, Radius.surface))
        #expect(Radius.sheet >= Radius.surface)
    }

    private func resolved(_ color: NSColor, in appearance: NSAppearance.Name) -> NSColor? {
        var result: NSColor?
        NSAppearance(named: appearance)?.performAsCurrentDrawingAppearance {
            result = color.usingColorSpace(.sRGB)
        }
        return result
    }
}
