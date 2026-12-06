import Foundation
import SwiftUI
import Testing

@testable import BrowserDesign

@Suite struct WindowTintTests {
    private let plum = WindowTint.RGB(red: 0.36, green: 0.18, blue: 0.36)
    private let paleClay = WindowTint.RGB(red: 0.95, green: 0.89, blue: 0.85)

    @Test func navyTurnsTheBarsWordsWhiteInLightOnly() {
        #expect(WindowTint.navy.barColorScheme(in: .light) == .dark)
        #expect(WindowTint.navy.barColorScheme(in: .dark) == nil)
    }

    @Test(arguments: [WindowTint.system, .sky, .sand, .sage, .rose])
    func aPaleTintLeavesTheBarInTheWindowsScheme(tint: WindowTint) {
        #expect(tint.barColorScheme(in: .light) == nil)
        #expect(tint.barColorScheme(in: .dark) == nil)
    }

    @Test func aDeepColorOfYourOwnTurnsTheBarsWordsWhite() {
        #expect(plum.isDeep)
        #expect(WindowTint.custom(plum).barColorScheme(in: .light) == .dark)
        #expect(WindowTint.custom(plum).barColorScheme(in: .dark) == nil)
    }

    @Test func aPaleColorOfYourOwnKeepsDarkWordsEvenInDark() {
        #expect(!paleClay.isDeep)
        #expect(WindowTint.custom(paleClay).barColorScheme(in: .light) == nil)
        #expect(WindowTint.custom(paleClay).barColorScheme(in: .dark) == .light)
    }

    @Test func luminanceRunsFromBlackToWhite() {
        #expect(WindowTint.RGB(red: 0, green: 0, blue: 0).luminance == 0)
        #expect(abs(WindowTint.RGB(red: 1, green: 1, blue: 1).luminance - 1) < 0.0001)
    }

    @Test func aTintSurvivesBeingStored() throws {
        for tint in WindowTint.presets + [.custom(plum)] {
            let data = try JSONEncoder().encode(tint)
            #expect(try JSONDecoder().decode(WindowTint.self, from: data) == tint)
        }
    }
}

@Suite struct GlassFallbackTests {
    @Test func glassNeedsTheStyleAndTransparency() {
        #expect(FloatingGround.resolve(style: .glass, reduceTransparency: false) == .glass)
        #expect(FloatingGround.resolve(style: .glass, reduceTransparency: true) == .solid)
        #expect(FloatingGround.resolve(style: .classic, reduceTransparency: false) == .solid)
        #expect(FloatingGround.resolve(style: .classic, reduceTransparency: true) == .solid)
    }

    @Test func reduceTransparencyShowsTheTintedToolbarOpaque() {
        let plain = ToolbarGround.resolve(tint: .sky, colorScheme: .light, reduceTransparency: false)
        #expect(plain == ToolbarGround(visibility: .automatic, colorScheme: nil))
        let reduced = ToolbarGround.resolve(tint: .sky, colorScheme: .light, reduceTransparency: true)
        #expect(reduced == ToolbarGround(visibility: .visible, colorScheme: nil))
    }

    @Test func aDeepTintStillTurnsTheWordsWhite() {
        for reduce in [false, true] {
            let ground = ToolbarGround.resolve(tint: .navy, colorScheme: .light, reduceTransparency: reduce)
            #expect(ground == ToolbarGround(visibility: .visible, colorScheme: .dark))
        }
    }
}
