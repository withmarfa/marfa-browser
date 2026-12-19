import AppKit
import BrowserCore
import Foundation
import TestSupport
import Testing

@testable import BrowserShell

/// A picture source that counts its calls and holds each answer until the test lets it go.
@MainActor
private final class CountingThumbnails: ItemPreviewing {
    private(set) var calls = 0
    /// The items whose own picture was asked for, in order.
    private(set) var asked: [String] = []
    private(set) var inFlight = 0
    private(set) var mostInFlight = 0
    private var held: [CheckedContinuation<Void, Never>] = []
    let thumbnail: ItemThumbnail?
    let holds: Bool

    init(thumbnail: ItemThumbnail?, holds: Bool) {
        self.thumbnail = thumbnail
        self.holds = holds
    }

    func thumbnail(of itemID: String) async throws -> ItemThumbnail? {
        asked.append(itemID)
        return await answer()
    }

    func cardMap(of place: CardPlace, size: CGSize, scale: CGFloat, dark: Bool) async -> ItemThumbnail? {
        await answer()
    }

    func cardPicture(of file: CardFile, mimeType: String, size: CGSize, scale: CGFloat, download: Bool) async
        -> CardFilePicture
    {
        await answer().map(CardFilePicture.made) ?? .none
    }

    private func answer() async -> ItemThumbnail? {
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
    private let names = TypeNames([
        TypeEntry(id: "core.event", label: "Event", plural: "Events", icon: "lucide:calendar")
    ])

    private func row(_ id: String) throws -> CardPictureAsk {
        var row = ItemRow.make(id, type: "core.picture")
        row.hasThumbnail = true
        return try ask(row)
    }

    private func ask(_ row: ItemRow, matWidth: CGFloat = 200) throws -> CardPictureAsk {
        try #require(CardPictureAsk(row, names: names, matWidth: matWidth, scale: 2, dark: false))
    }

    private func notAPicture() -> ItemThumbnail {
        ItemThumbnail(bytes: Data("not a picture".utf8))
    }

    private func aPicture() throws -> ItemThumbnail {
        let image = NSImage(size: NSSize(width: 960, height: 600), flipped: false) { rect in
            NSColor.systemTeal.setFill()
            rect.fill()
            return true
        }
        let tiff = try #require(image.tiffRepresentation)
        let png = try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
        return ItemThumbnail(bytes: png)
    }

    @Test func aCardThatLeavesBeforeItSettlesReadsNothing() async throws {
        let files = CountingThumbnails(thumbnail: nil, holds: false)
        let pictures = CardPictures(settle: .milliseconds(150))
        let a = try row("a")
        let task = Task { await pictures.picture(for: a, from: files) }
        task.cancel()
        #expect(await task.value == nil)
        #expect(files.calls == 0)
    }

    @Test func atMostFourPicturesAreReadAtOnce() async throws {
        let files = CountingThumbnails(thumbnail: nil, holds: true)
        let pictures = CardPictures(settle: .zero, limit: 4)
        let asks = try (0..<8).map { try row("p\($0)") }
        let tasks = asks.map { ask in Task { await pictures.picture(for: ask, from: files) } }
        try await reach { files.heldCount == 4 && pictures.gate.queued == 4 }
        #expect(files.calls == 4)
        for _ in 0..<8 {
            // A release with no read held does nothing, and the read it was meant for would never end.
            try await reach { files.heldCount > 0 }
            files.releaseOne()
        }
        for task in tasks { _ = await task.value }
        #expect(files.calls == 8)
        #expect(files.mostInFlight == 4)
    }

    @Test func aCardCancelledWhileWaitingForAPlaceNeverReads() async throws {
        let files = CountingThumbnails(thumbnail: nil, holds: true)
        let pictures = CardPictures(settle: .zero, limit: 1)
        let (a, b) = (try row("a"), try row("b"))
        let first = Task { await pictures.picture(for: a, from: files) }
        try await reach { files.heldCount == 1 }
        let second = Task { await pictures.picture(for: b, from: files) }
        try await reach { pictures.gate.queued == 1 }
        second.cancel()
        #expect(await second.value == nil)
        files.releaseOne()
        _ = await first.value
        #expect(files.calls == 1)
    }

    @Test func aBrokenThumbnailIsNotReadAgain() async throws {
        let files = CountingThumbnails(thumbnail: notAPicture(), holds: false)
        let pictures = CardPictures(settle: .zero)
        #expect(await pictures.picture(for: try row("a"), from: files) == nil)
        #expect(await pictures.picture(for: try row("a"), from: files) == nil)
        #expect(files.calls == 1)
    }

    @Test func aThumbnailIsCutToTheCardsSizeAndKept() async throws {
        let files = CountingThumbnails(thumbnail: try aPicture(), holds: false)
        let pictures = CardPictures(settle: .zero)
        let image = try #require(await pictures.picture(for: try row("a"), from: files))
        #expect(max(image.size.width, image.size.height) == CGFloat(CardPictures.longestSide))
        #expect(pictures.cached(try row("a")) != nil)
        _ = await pictures.picture(for: try row("a"), from: files)
        #expect(files.calls == 1)
    }

    @Test func anItemWithNoThumbnailIsNotReadAgain() async throws {
        let files = CountingThumbnails(thumbnail: nil, holds: false)
        let pictures = CardPictures(settle: .zero)
        #expect(await pictures.picture(for: try row("a"), from: files) == nil)
        #expect(await pictures.picture(for: try row("a"), from: files) == nil)
        #expect(files.calls == 1)
    }

    @Test func aMapIsNotReadBeforeItsCardIsMeasured() async throws {
        let maps = CountingThumbnails(thumbnail: try aPicture(), holds: false)
        let pictures = CardPictures(settle: .zero)
        var event = ItemRow.make("e", type: "core.event")
        event.card = CardContent(place: CardPlace(latitude: 38.7, longitude: -9.1))
        #expect(await pictures.picture(for: try ask(event, matWidth: 0), from: maps) == nil)
        #expect(maps.calls == 0)
        let map = try #require(await pictures.picture(for: try ask(event), from: maps))
        #expect(max(map.size.width, map.size.height) == CGFloat(try ask(event).longestSide))
        #expect(maps.calls == 1)
    }

    @Test func aMapReadCancelledWhileItRunsGivesItsPlaceBack() async throws {
        let maps = WaitingPreviews()
        let pictures = CardPictures(settle: .zero, limit: 1)
        let (first, second) = (try ask(place("a")), try ask(place("b")))
        let cancelled = Task { await pictures.picture(for: first, from: maps) }
        try await reach { maps.waiting == 1 }
        cancelled.cancel()
        #expect(await cancelled.value == nil)
        maps.answer = try aPicture()
        #expect(await pictures.picture(for: second, from: maps) != nil)
    }

    @Test func aDownloadTakesItsOwnPlaceSoOtherPicturesNeverWaitBehindIt() async throws {
        let files = WaitingPreviews()
        let pictures = CardPictures(settle: .zero, limit: 1)
        let (first, second) = (try ask(file("a")), try ask(file("b")))
        let download = Task { await pictures.picture(for: first, from: files) }
        try await reach { files.downloading == 1 }
        let next = Task { await pictures.picture(for: second, from: files) }
        try await reach { pictures.downloads.queued == 1 }

        files.answer = try aPicture()
        #expect(await pictures.picture(for: try ask(place("c")), from: files) != nil)
        #expect(await pictures.picture(for: try row("d"), from: files) != nil)
        #expect(files.downloading == 1)

        // Like the copy's download, the first ends only when its bytes arrive, whatever its card does.
        download.cancel()
        next.cancel()
        #expect(await next.value == nil)
        files.finishDownloads()
        #expect(await download.value == nil)
        #expect(files.downloadsStarted == 1)
    }

    @Test func aCardComingOnScreenAsksForItsMapAtTheWidthOfTheCardsBesideIt() throws {
        let pictures = CardPictures(settle: .zero)
        #expect(pictures.matWidth(measured: nil, at: .grid) == 0)
        pictures.measured(203, at: .grid)
        #expect(pictures.matWidth(measured: nil, at: .grid) == 203)
        #expect(pictures.matWidth(measured: 190, at: .grid) == 190)
        #expect(pictures.matWidth(measured: nil, at: .home) == 0)
        #expect(
            try ask(place("a"), matWidth: pictures.matWidth(measured: nil, at: .grid)).key
                == ask(place("a"), matWidth: 203).key)
    }

    @Test func manySongsOfOneAlbumReadItsCoverOnce() async throws {
        let files = CountingThumbnails(thumbnail: try aPicture(), holds: true)
        let pictures = CardPictures(settle: .zero)
        let asks = try (0..<20).map { try ask(song("s\($0)")) }
        let tasks = asks.map { ask in Task { await pictures.picture(for: ask, from: files) } }
        try await reach { files.heldCount == 1 }
        files.releaseOne()
        for task in tasks { #expect(await task.value != nil) }
        #expect(files.asked == ["al"])
        _ = await pictures.picture(for: try ask(song("s20")), from: files)
        #expect(files.calls == 1)
    }

    @Test func aCoverStillShowsWhenTheFirstCardAskingForItLeaves() async throws {
        let files = CountingThumbnails(thumbnail: try aPicture(), holds: true)
        let pictures = CardPictures(settle: .zero)
        let (first, second) = (try ask(song("s1")), try ask(song("s2")))
        let leaving = Task { await pictures.picture(for: first, from: files) }
        try await reach { files.heldCount == 1 }
        let staying = Task { await pictures.picture(for: second, from: files) }
        leaving.cancel()
        files.releaseOne()
        #expect(await leaving.value == nil)
        try await reach { files.heldCount == 1 }
        files.releaseOne()
        #expect(await staying.value != nil)
        #expect(files.calls == 2)
    }

    private func song(_ id: String) -> ItemRow {
        var row = ItemRow.make(id, type: "core.media.song")
        row.card = CardContent(cover: .album(id: "al", updated: Date(timeIntervalSince1970: 1_000_000)))
        return row
    }

    private func place(_ id: String) -> ItemRow {
        var event = ItemRow.make(id, type: "core.event")
        event.card = CardContent(place: CardPlace(latitude: 38.7, longitude: -9.1))
        return event
    }

    private func file(_ id: String) -> ItemRow {
        var row = ItemRow.make(id, type: "core.file")
        row.card = CardContent(mimeType: "image/png", file: CardFile(hash: id, size: 1_000))
        return row
    }
}

/// Pictures read as the app's backend reads them: a map waits until it is drawn and ends at once when its card goes,
/// and a file not on this Mac is downloaded, which nothing cancels.
@MainActor
private final class WaitingPreviews: ItemPreviewing {
    /// What a map or thumbnail answers; until it is set, a map waits.
    var answer: ItemThumbnail?
    private(set) var waiting = 0
    private(set) var downloading = 0
    private(set) var downloadsStarted = 0
    private var downloads: [CheckedContinuation<Void, Never>] = []

    func thumbnail(of itemID: String) async throws -> ItemThumbnail? { answer }

    func cardMap(of place: CardPlace, size: CGSize, scale: CGFloat, dark: Bool) async -> ItemThumbnail? {
        if let answer { return answer }
        waiting += 1
        defer { waiting -= 1 }
        try? await Task.sleep(for: .seconds(3_600))
        return nil
    }

    func cardPicture(of file: CardFile, mimeType: String, size: CGSize, scale: CGFloat, download: Bool) async
        -> CardFilePicture
    {
        guard download else { return .needsDownload }
        downloadsStarted += 1
        downloading += 1
        await withCheckedContinuation { downloads.append($0) }
        downloading -= 1
        return .none
    }

    func finishDownloads() {
        for download in downloads { download.resume() }
        downloads = []
    }
}
