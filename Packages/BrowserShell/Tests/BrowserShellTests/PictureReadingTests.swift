import AppKit
import Foundation
import ImageIO
import TestSupport
import Testing
import UniformTypeIdentifiers

@testable import BrowserShell

@MainActor
struct PictureReadingTests {
    /// A picture of `width` by `height` pixels in a folder of its own, at `dpi` when given.
    private func picture(width: Int, height: Int, dpi: Double? = nil) throws -> (url: URL, folder: URL) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "picture-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "Large.png")
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(NSColor.systemTeal.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let destination = try #require(
            CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        var properties: [CFString: Any] = [:]
        if let dpi {
            properties[kCGImagePropertyDPIWidth] = dpi
            properties[kCGImagePropertyDPIHeight] = dpi
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        try #require(CGImageDestinationFinalize(destination))
        return (url, folder)
    }

    private func pixels(_ picture: DecodedPicture) throws -> (width: Int, height: Int) {
        let cg = try #require(picture.image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        return (cg.width, cg.height)
    }

    @Test func aLargePictureIsDecodedNoLargerThanAskedAndKeepsItsProportions() async throws {
        let (url, folder) = try picture(width: 6000, height: 4000)
        defer { try? FileManager.default.removeItem(at: folder) }
        let read = try #require(await PictureReading.read(url, longestSide: 1024))
        let size = try pixels(read)
        #expect(size.width == 1024)
        #expect(size.height == 683)
        #expect(read.decodedSide == 1024)
        #expect(read.fullSide == 6000)
        #expect(read.naturalSize == CGSize(width: 6000, height: 4000))
    }

    @Test func aPictureAskedForAllOfItIsDecodedWhole() async throws {
        let (url, folder) = try picture(width: 3000, height: 2000)
        defer { try? FileManager.default.removeItem(at: folder) }
        let whole = try #require(await PictureReading.read(url, longestSide: nil))
        #expect(try pixels(whole) == (3000, 2000))
        let larger = try #require(await PictureReading.read(url, longestSide: 9000))
        #expect(try pixels(larger) == (3000, 2000))
    }

    @Test func aPicturesNaturalSizeFollowsItsResolution() async throws {
        let (url, folder) = try picture(width: 1440, height: 720, dpi: 144)
        defer { try? FileManager.default.removeItem(at: folder) }
        let read = try #require(await PictureReading.read(url, longestSide: 256))
        #expect(read.naturalSize == CGSize(width: 720, height: 360))
        #expect(read.fullSide == 1440)
    }

    @Test func aFileThatIsNotAPictureReadsAsNone() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "picture-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Words.png")
        try Data("not a picture".utf8).write(to: url)
        #expect(await PictureReading.read(url, longestSide: 512) == nil)
        #expect(await PictureReading.read(folder.appending(path: "Missing.png"), longestSide: 512) == nil)
    }

    @Test func anSvgReadsAsAVectorPictureWithItsSize() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "picture-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Shape.svg")
        let svg = """
            <svg xmlns="http://www.w3.org/2000/svg" width="120" height="60" viewBox="0 0 120 60">\
            <rect width="120" height="60" fill="teal"/></svg>
            """
        try Data(svg.utf8).write(to: url)
        let read = try #require(await PictureReading.read(url, longestSide: 256))
        #expect(read.isVector)
        #expect(read.naturalSize == CGSize(width: 120, height: 60))
        #expect(read.fullSide == 120)
        let room = CGSize(width: 900, height: 600)
        #expect(PictureReading.longestSide(viewport: room, scale: 2, zoom: 4, picture: read) == nil)
    }

    @Test func aCancelledReadDecodesNothing() async throws {
        let (url, folder) = try picture(width: 3000, height: 2000)
        defer { try? FileManager.default.removeItem(at: folder) }
        let task = Task { await PictureReading.read(url, longestSide: 512) }
        task.cancel()
        #expect(await task.value == nil)
    }

    @Test func decodingLeavesTheMainActorFree() async throws {
        let (url, folder) = try picture(width: 6000, height: 4000)
        defer { try? FileManager.default.removeItem(at: folder) }
        var ticks = 0
        let ticker = Task { @MainActor in
            while !Task.isCancelled {
                ticks += 1
                await Task.yield()
            }
        }
        try await reach { ticks >= 3 }
        let before = ticks
        let read = await PictureReading.read(url, longestSide: nil)
        let during = ticks - before
        ticker.cancel()
        #expect(read != nil)
        #expect(during > 0)
    }

    // MARK: Size to decode at

    private func decoded(natural: CGSize, full: Int) throws -> DecodedPicture {
        DecodedPicture(
            url: URL(fileURLWithPath: "/x.png"), image: NSImage(), naturalSize: natural, fullSide: full, decodedSide: 0)
    }

    @Test func aFittedPictureIsDecodedAtTheRoomItHasInPixels() throws {
        let room = CGSize(width: 900, height: 600)
        #expect(PictureReading.longestSide(viewport: room, scale: 2, zoom: nil, picture: nil) == 2048)
        #expect(PictureReading.longestSide(viewport: room, scale: 1, zoom: nil, picture: nil) == 1024)
        let small = try decoded(natural: CGSize(width: 800, height: 500), full: 800)
        #expect(PictureReading.longestSide(viewport: room, scale: 1, zoom: nil, picture: small) == nil)
    }

    @Test func aZoomDecodesLargerUntilItHasAllThePicture() throws {
        let room = CGSize(width: 900, height: 600)
        let large = try decoded(natural: CGSize(width: 6000, height: 4000), full: 6000)
        #expect(PictureReading.longestSide(viewport: room, scale: 2, zoom: 0.5, picture: large) == nil)
        #expect(PictureReading.longestSide(viewport: room, scale: 2, zoom: 0.25, picture: large) == 3072)
        #expect(PictureReading.longestSide(viewport: room, scale: 2, zoom: 1, picture: large) == nil)
        #expect(PictureReading.longestSide(viewport: room, scale: 1, zoom: 4, picture: large) == nil)
        #expect(PictureReading.longestSide(viewport: room, scale: 1, zoom: 0.25, picture: large) == 1536)
    }

    @Test func aWindowBeingResizedDoesNotChangeTheSizeAtEachStep() {
        let sizes = Set(
            (900...1000).map {
                PictureReading.longestSide(viewport: CGSize(width: $0, height: 600), scale: 1, zoom: nil, picture: nil)
            })
        #expect(sizes == [1024])
    }
}
