import BrowserCore
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import MarfaConnection

/// Making a card's picture of a file on this Mac, and keeping the pictures made.
struct CardPictureMakerTests {
    private func scratch() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "card-pictures-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    @Test func aPictureKeptUnderAKeyIsReadBackOnlyUnderThatKey() async throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let maker = CardPictureMaker(folder: root)
        let place = try #require(CardPlace(latitude: 38.7, longitude: -9.1))
        let size = CGSize(width: 176, height: 108)
        let light = CardPictureMaker.mapKey(place, size: size, scale: 2, dark: false)

        await maker.keep(Data("map".utf8), as: light, trim: true)
        #expect(await maker.kept(light) == Data("map".utf8))
        #expect(await maker.kept(CardPictureMaker.mapKey(place, size: size, scale: 2, dark: true)) == nil)
        #expect(await maker.kept(CardPictureMaker.mapKey(place, size: size, scale: 1, dark: false)) == nil)
        #expect(await CardPictureMaker(folder: nil).kept(light) == nil)
    }

    @Test func quickLookDrawsTheFirstPageOfATextFile() async throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "notes", directoryHint: .notDirectory)
        try Data("Shall we book the tram tour for Saturday?\n".utf8).write(to: file)

        let bytes = try #require(
            await CardPictureMaker.preview(of: file, type: .plainText, size: CGSize(width: 120, height: 160), scale: 2))
        let source = try #require(CGImageSourceCreateWithData(bytes as CFData, nil))
        #expect(CGImageSourceGetType(source) as String? == UTType.heic.identifier)
        #expect(CGImageSourceGetCount(source) == 1)
    }
}
