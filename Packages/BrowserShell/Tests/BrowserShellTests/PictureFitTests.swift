import AppKit
import BrowserDesign
import SwiftUI
import TestSupport
import Testing

@testable import BrowserShell

/// What a picture's Fit draws, read from a window that is never shown.
@MainActor @Suite struct PictureFitTests {
    private let page = CGSize(width: 600, height: 400)

    /// A tall picture, solid red, four times as high as it is wide.
    private func tallPicture() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "picture-fit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "Tall.png")
        let image = NSImage(size: NSSize(width: 400, height: 1600), flipped: false) { rect in
            NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1).setFill()
            rect.fill()
            return true
        }
        let tiff = try #require(image.tiffRepresentation)
        let png = try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
        try png.write(to: url)
        return url
    }

    /// The box of the red picture as drawn, in points from the page's top left, or `nil` while none is drawn.
    private func pictureBox(in bitmap: NSBitmapImageRep) -> CGRect? {
        let scale = CGFloat(bitmap.pixelsWide) / page.width
        var left = Int.max
        var right = -1
        var top = Int.max
        var bottom = -1
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                    color.redComponent > 0.8, color.greenComponent < 0.3, color.blueComponent < 0.3
                else { continue }
                left = min(left, x)
                right = max(right, x)
                top = min(top, y)
                bottom = max(bottom, y)
            }
        }
        guard right >= 0 else { return nil }
        return CGRect(
            x: CGFloat(left) / scale, y: CGFloat(top) / scale, width: CGFloat(right - left + 1) / scale,
            height: CGFloat(bottom - top + 1) / scale)
    }

    @Test func fitShowsTheWholePictureInTheRoomItHas() async throws {
        let url = try tallPicture()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let host = OffscreenHost(
            PictureViewer(url: url).frame(width: page.width, height: page.height), in: .light, size: page)
        var box: CGRect?
        let drawn = await eventually {
            host.layout()
            box = (try? host.bitmap()).flatMap(pictureBox)
            return box != nil
        }
        try #require(drawn, "No picture was drawn.")
        let picture = try #require(box)
        #expect(picture.minY >= -1 && picture.maxY <= page.height + 1, "The picture runs off the page: \(picture).")
        #expect(abs(picture.height - page.height) <= 2, "The picture is \(picture.height) high, not the page's height.")
        #expect(abs(picture.width - page.height / 4) <= 2, "The picture is \(picture.width) wide, not a quarter.")
        #expect(abs(picture.midX - page.width / 2) <= 2)
    }
}
