import AppKit
import SwiftUI
import Testing

@testable import BrowserDesign

@Suite struct InterfaceTextTests {
    @Test func atTheBaseSizeEveryStyleAndHeightIsTheDesignsOwn() {
        for style in TextStyle.allCases {
            #expect(style.pointSize(textSize: TextStyle.baseSize) == style.pointSize)
            #expect(style.linePoints(textSize: TextStyle.baseSize) == style.linePoints)
        }
        #expect(TextScale.points(RowHeight.list, textSize: TextStyle.baseSize) == RowHeight.list)
    }

    @Test func everyInterfaceStyleFollowsTheTextSizeInProportion() {
        #expect(TextStyle.body.pointSize(textSize: 24) == 24)
        #expect(TextStyle.headline.pointSize(textSize: 11) == 11)
        #expect(TextStyle.largeTitle.pointSize(textSize: 24) == 48)
        #expect(TextStyle.callout.pointSize(textSize: 11) == 10)
        #expect(TextScale.points(RowHeight.list, textSize: 24) == 66)
        #expect(TextScale.points(RowHeight.list, textSize: 11) == 30)
    }

    @Test func anItemsTextKeepsItsOwnSize() {
        #expect(TextStyle.reading.pointSize(textSize: 24) == TextStyle.reading.pointSize)
        #expect(TextStyle.reading.linePoints(textSize: 11) == TextStyle.reading.linePoints)
    }

    @Test func theWeightsAreTheDesigns() {
        #expect(TextStyle.largeTitle.weight == .bold)
        #expect(TextStyle.title2.weight == .semibold)
        #expect(TextStyle.headline.weight == .semibold)
        #expect(TextStyle.body.weight == .regular)
        #expect(TextStyle.field.weight == .regular)
        #expect(TextStyle.field.pointSize == TextStyle.title2.pointSize)
        #expect(TextStyle.field.linePoints == TextStyle.title2.linePoints)
    }
}

@Suite struct HighlightColourTests {
    @Test func theYellowIsTheDesignsHighlightToken() throws {
        let token = try #require(
            NSColor(named: ColorAsset.highlight.rawValue, bundle: DesignResources.bundle)?.usingColorSpace(.sRGB))
        #expect(HighlightColour.yellow.pageColour(in: .aqua) == "#ffcc0061")
        #expect(abs(token.alphaComponent - HighlightColour.strength) < 0.001)
    }

    @Test func eachNamedColourHasALightAndADarkValue() {
        for colour in HighlightColour.named {
            let light = colour.pageColour(in: .aqua)
            let dark = colour.pageColour(in: .darkAqua)
            #expect(light != nil && dark != nil)
            #expect(light != dark, "\(colour) has a dark value of its own.")
            #expect(light?.hasSuffix("61") == true, "Every highlight is drawn at the token's strength.")
        }
    }

    @Test func theAccentIsDrawnAtTheSameStrength() {
        let accent = HighlightColour.accent(NSColor(srgbRed: 1, green: 0, blue: 0.5, alpha: 1))
        #expect(accent.pageColour(in: .aqua) == "#ff008061")
        #expect(accent.pageColour(in: .darkAqua) == "#ff008061")
    }
}

@Suite struct MenuIconsTests {
    @Test func menusShowTheirIconsUnlessSettingsSaysOtherwise() {
        #expect(EnvironmentValues().menuIcons == .shown)
        #expect(EnvironmentValues().interfaceTextSize == TextStyle.baseSize)
    }
}
