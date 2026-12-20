import AppKit
import BrowserDesign
import Foundation
import Testing

@testable import ItemEditor

/// The link symbol the app draws for the page's heading, which the page shows in a square of the same side.
@MainActor
struct EditorHeadingIconTests {
    @Test func theLinkSymbolFillsItsSquareAndIsCentredInIt() throws {
        let side = IconSize.smallButton
        let address = try #require(EditorHeading.symbol(.link, side: side))
        let data = try #require(Data(base64Encoded: String(address.dropFirst("data:image/png;base64,".count))))
        let bitmap = try #require(NSBitmapImageRep(data: data))
        var inked: (minX: Int, minY: Int, maxX: Int, maxY: Int) = (.max, .max, .min, .min)
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.1 {
                inked = (min(inked.minX, x), min(inked.minY, y), max(inked.maxX, x), max(inked.maxY, y))
            }
        }
        let pixels = Double(bitmap.pixelsWide)
        let wide = Double(inked.maxX - inked.minX + 1)
        let high = Double(inked.maxY - inked.minY + 1)
        // The symbol is fitted to the square, so it spans most of it, less the margin the symbol's own picture keeps.
        #expect(max(wide, high) > pixels * 0.7, "The symbol spans \(wide) by \(high) of \(pixels) pixels.")
        let middleX = Double(inked.minX + inked.maxX + 1) / 2
        let middleY = Double(inked.minY + inked.maxY + 1) / 2
        #expect(abs(middleX - pixels / 2) < pixels * 0.05, "The symbol's middle is at \(middleX) across.")
        #expect(abs(middleY - pixels / 2) < pixels * 0.05, "The symbol's middle is at \(middleY) down.")
    }
}
