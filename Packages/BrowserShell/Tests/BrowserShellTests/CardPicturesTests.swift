import AppKit
import BrowserCore
import Foundation
import Testing

@testable import BrowserShell

/// A thumbnail source that counts its calls and holds each answer until the test lets it go.
@MainActor
private final class CountingThumbnails: ItemPreviewing {
    private(set) var calls = 0
    private(set) var inFlight = 0
    private(set) var mostInFlight = 0
    private var held: [CheckedContinuation<Void, Never>] = []
    let thumbnail: ItemThumbnail?
    let holds: Bool

    init(thumbnail: ItemThumbnail?, holds: Bool) {
        self.thumbnail = thumbnail
        self.holds = holds
    }

    func excerpts(of itemIDs: [String]) async throws -> [String: String] { [:] }

    func thumbnail(of itemID: String) async throws -> ItemThumbnail? {
        calls += 1
        inFlight += 1
        mostInFlight = max(mostInFlight, inFlight)
        if holds { await withCheckedContinuation { held.append($0) } }
        inFlight -= 1
        return thumbnail
    }

    var heldCount: Int { held.count }

    func releaseOne() {
        if !held.isEmpty { held.removeFirst().resume() }
    }
}

@MainActor
struct CardPicturesTests {
    private func row(_ id: String) -> ItemRow {
        var row = ItemRow.make(id, type: "core.picture")
        row.hasThumbnail = true
        return row
    }

    private func notAPicture() -> ItemThumbnail {
        ItemThumbnail(mimeType: "image/png", bytes: Data("not a picture".utf8))
    }

    private func aPicture() throws -> ItemThumbnail {
        let image = NSImage(size: NSSize(width: 960, height: 600), flipped: false) { rect in
            NSColor.systemTeal.setFill()
            rect.fill()
            return true
        }
        let tiff = try #require(image.tiffRepresentation)
        let png = try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
        return ItemThumbnail(mimeType: "image/png", bytes: png)
    }

    private func settle(until done: () -> Bool) async {
        for _ in 0..<500 where !done() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func aCardThatLeavesBeforeItSettlesReadsNothing() async {
        let files = CountingThumbnails(thumbnail: nil, holds: false)
        let pictures = CardPictures(settle: .milliseconds(150))
        let task = Task { await pictures.picture(for: row("a"), from: files) }
        task.cancel()
        #expect(await task.value == nil)
        #expect(files.calls == 0)
    }

    @Test func atMostFourPicturesAreReadAtOnce() async throws {
        let files = CountingThumbnails(thumbnail: nil, holds: true)
        let pictures = CardPictures(settle: .zero, limit: 4)
        let tasks = (0..<8).map { n in Task { await pictures.picture(for: row("p\(n)"), from: files) } }
        await settle { files.heldCount == 4 }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(files.calls == 4)
        for _ in 0..<8 {
            files.releaseOne()
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(10))
        }
        for task in tasks { _ = await task.value }
        #expect(files.calls == 8)
        #expect(files.mostInFlight == 4)
    }

    @Test func aCardCancelledWhileWaitingForAPlaceNeverReads() async {
        let files = CountingThumbnails(thumbnail: nil, holds: true)
        let pictures = CardPictures(settle: .zero, limit: 1)
        let first = Task { await pictures.picture(for: row("a"), from: files) }
        await settle { files.heldCount == 1 }
        let second = Task { await pictures.picture(for: row("b"), from: files) }
        try? await Task.sleep(for: .milliseconds(50))
        second.cancel()
        #expect(await second.value == nil)
        files.releaseOne()
        _ = await first.value
        #expect(files.calls == 1)
    }

    @Test func aBrokenThumbnailIsNotReadAgain() async throws {
        let files = CountingThumbnails(thumbnail: notAPicture(), holds: false)
        let pictures = CardPictures(settle: .zero)
        #expect(await pictures.picture(for: row("a"), from: files) == nil)
        #expect(await pictures.picture(for: row("a"), from: files) == nil)
        #expect(files.calls == 1)
    }

    @Test func aThumbnailIsCutToTheCardsSizeAndKept() async throws {
        let files = CountingThumbnails(thumbnail: try aPicture(), holds: false)
        let pictures = CardPictures(settle: .zero)
        let image = try #require(await pictures.picture(for: row("a"), from: files))
        #expect(max(image.size.width, image.size.height) == CGFloat(CardPictures.longestSide))
        #expect(pictures.cached(for: row("a")) != nil)
        _ = await pictures.picture(for: row("a"), from: files)
        #expect(files.calls == 1)
    }

    @Test func anItemWithNoThumbnailIsNotReadAgain() async {
        let files = CountingThumbnails(thumbnail: nil, holds: false)
        let pictures = CardPictures(settle: .zero)
        #expect(await pictures.picture(for: row("a"), from: files) == nil)
        #expect(await pictures.picture(for: row("a"), from: files) == nil)
        #expect(files.calls == 1)
    }

    @Test func onlyAnItemThatSaysItHasAThumbnailShowsAPicture() {
        var withPicture = ItemRow.make("a")
        #expect(!CardPictures.showsPicture(withPicture))
        withPicture.hasThumbnail = true
        #expect(CardPictures.showsPicture(withPicture))
    }
}
