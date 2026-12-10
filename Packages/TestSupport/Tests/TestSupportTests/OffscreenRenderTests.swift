import AppKit
import SwiftUI
import Testing

@testable import TestSupport

/// A part with a red mark in the top left corner and a shadow that falls 14 points below it.
private struct PartWithShadow: View {
    static let size = NSSize(width: 240, height: 160)

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.white
            RoundedRectangle(cornerRadius: 8).fill(Color(.sRGB, red: 0, green: 0, blue: 1))
                .frame(width: 100, height: 40).shadow(color: .black, radius: 4, y: 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Color(.sRGB, red: 1, green: 0, blue: 0).frame(width: 10, height: 10)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }
}

/// Every render suite draws through `OffscreenRender`, so one picture checks them all: it is as large as the view, it
/// holds more than one color, it is the right way up, and the shadow is below the part.
@MainActor
struct OffscreenRenderTests {
    @Test func aPictureIsDrawnTheRightSizeInColorWithItsShadowBelowItsPart() throws {
        let host = OffscreenHost(PartWithShadow(), in: .light)
        let bitmap = try host.bitmap()
        let scale = CGFloat(bitmap.pixelsWide) / PartWithShadow.size.width
        #expect(bitmap.size == PartWithShadow.size)
        #expect(CGFloat(bitmap.pixelsHigh) == PartWithShadow.size.height * scale)

        var colors = Set<String>()
        var part: ClosedRange<Int>?
        var shadow: [Int] = []
        var markRow: Int?
        let middle = bitmap.pixelsWide / 2
        for row in 0..<bitmap.pixelsHigh {
            let color = try #require(bitmap.colorAt(x: middle, y: row)?.usingColorSpace(.sRGB))
            colors.insert(
                String(format: "%.1f %.1f %.1f", color.redComponent, color.greenComponent, color.blueComponent))
            if color.blueComponent > 0.8 && color.redComponent < 0.2 {
                part = (part?.lowerBound ?? row)...row
            } else if abs(color.redComponent - color.blueComponent) < 0.05 && color.redComponent < 0.5 {
                shadow.append(row)
            }
            let corner = try #require(bitmap.colorAt(x: 2, y: row)?.usingColorSpace(.sRGB))
            if markRow == nil, corner.redComponent > 0.8, corner.blueComponent < 0.2 { markRow = row }
        }

        #expect(colors.count > 2, "The picture has only \(colors.count) color.")
        let drawn = try #require(part, "The part is not in the picture.")
        #expect(markRow == 0, "The picture is upside down: the mark in the top left is at row \(markRow ?? -1).")
        #expect(!shadow.isEmpty && shadow.allSatisfy { $0 > drawn.upperBound }, "The shadow is not below the part.")
    }
}
