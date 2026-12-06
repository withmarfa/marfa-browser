import Foundation
import Testing

@testable import ItemEditor

struct TextRescueTests {
    @Test func textKeptComesBackByteForByte() throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let text = "a  \r\nb\u{0301}\t\n"
        let place = try #require(scratch.rescue.keep(text, itemID: "item-1", part: "body"))
        #expect(FileManager.default.fileExists(atPath: place.path))
        #expect(scratch.rescue.kept(itemID: "item-1", part: "body") == text)
        #expect(scratch.rescue.kept(itemID: "item-1", part: "title") == nil)
    }

    @Test func aLaterCopyReplacesTheEarlierAndReleaseRemovesIt() {
        let scratch = Scratch()
        defer { scratch.remove() }
        scratch.rescue.keep("first", itemID: "item-1", part: "body")
        scratch.rescue.keep("second", itemID: "item-1", part: "body")
        #expect(scratch.rescue.kept(itemID: "item-1", part: "body") == "second")
        scratch.rescue.release(itemID: "item-1", part: "body")
        #expect(scratch.rescue.kept(itemID: "item-1", part: "body") == nil)
        scratch.rescue.release(itemID: "item-1", part: "body")
    }

    @Test func anItemNamedLikeAPathStaysInsideTheFolder() throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let place = try #require(scratch.rescue.keep("x", itemID: "../escape/ item:1", part: "body"))
        #expect(place.deletingLastPathComponent().standardizedFileURL == scratch.directory.standardizedFileURL)
    }
}
