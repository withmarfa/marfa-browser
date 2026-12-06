import BrowserCore
import Foundation
import Testing

import enum Marfa.Completeness

@testable import BrowserShell

/// A file source that holds its answer until the test lets it go.
@MainActor
private final class SlowFiles: ItemFileAccess {
    private var waiting: CheckedContinuation<Void, Never>?
    let copy: URL

    init(copy: URL) { self.copy = copy }

    func fileCopy(of itemID: String) async throws -> URL? {
        await withCheckedContinuation { waiting = $0 }
        return copy
    }

    func release() { waiting?.resume() }
    var isWaiting: Bool { waiting != nil }
}

@MainActor
struct ItemViewerTests {
    private func copyOnDisk() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "viewer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "File.txt")
        try Data("x".utf8).write(to: url)
        return url
    }

    @Test func aCopyThatArrivesAfterCancellationIsRemovedAndSetsNothing() async throws {
        let url = try copyOnDisk()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let files = SlowFiles(copy: url)
        let load = ItemFileLoad()
        let task = Task { await load.load("a", from: files) }
        while !files.isWaiting { await Task.yield() }
        task.cancel()
        files.release()
        await task.value
        #expect(load.state == .loading)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func discardRemovesOnlyItsOwnCopy() async throws {
        let url = try copyOnDisk()
        let other = try copyOnDisk()
        defer {
            try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: other.deletingLastPathComponent())
        }
        let files = SlowFiles(copy: url)
        let load = ItemFileLoad()
        let task = Task { await load.load("a", from: files) }
        while !files.isWaiting { await Task.yield() }
        files.release()
        await task.value
        #expect(load.state == .ready(url))
        load.discard()
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(FileManager.default.fileExists(atPath: other.path))
    }

    @Test func datesFollowTheLocale() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let lastYear = ItemFacts.when(now - 40 * 86_400, now, calendar, Locale(identifier: "en_GB"))
        #expect(lastYear.contains("2026") && lastYear.contains("Dec"))
        let thisYear = ItemFacts.when(now - 3 * 86_400, now, calendar, Locale(identifier: "en_GB"))
        #expect(!thisYear.contains("2027") && thisYear.contains("Jan"))
        let american = ItemFacts.when(now, now, calendar, Locale(identifier: "en_US"))
        #expect(american.hasPrefix("Today, ") && american.contains("AM"))
        let german = ItemFacts.when(now - 3 * 86_400, now, calendar, Locale(identifier: "de_DE"))
        #expect(german.contains("Jan"))
    }

    @Test func aSavedPageMayShowOnlyItsOwnFile() {
        let file = URL(fileURLWithPath: "/tmp/a/Page.html")
        #expect(SavedPageNavigation.isSame(URL(string: "file:///tmp/a/Page.html#top")!, file))
        #expect(!SavedPageNavigation.isSame(URL(fileURLWithPath: "/tmp/a/Other.html"), file))
        #expect(!SavedPageNavigation.isSame(URL(string: "https://example.com/tmp/a/Page.html")!, file))
    }

    @Test func percentsAreFormatted() {
        #expect(ZoomBar.percent(0.75).contains("75"))
    }

    @Test func anItemNotOnThisMacYetIsKnownOnlyWhileNothingHasBeenSeen() {
        let source = FakeSource()
        let watcher = ItemWatcher(itemID: "a", source: source)
        let listing = source.itemListing("a")
        listing?.completeness = .partial
        #expect(watcher.hasNotArrived)
        listing?.isLoading = true
        #expect(!watcher.hasNotArrived)
        listing?.isLoading = false
        listing?.completeness = .complete
        #expect(!watcher.hasNotArrived)

        let arrived = FakeSource()
        arrived.world = [.make("b")]
        let seenWatcher = ItemWatcher(itemID: "b", source: arrived)
        _ = seenWatcher.status
        arrived.itemListing("b")?.rows = []
        arrived.itemListing("b")?.completeness = .partial
        #expect(!seenWatcher.hasNotArrived)
    }
}

@MainActor @Test func aSavedPageMayLoadOnlyFilesBesideItsOwnCopy() throws {
    let file = URL(filePath: "/tmp/Marfa.Browser/Quick Look/42/A1B2/Page (1).html")
    let data = try #require(WebPageViewer.rules(for: file).data(using: .utf8))
    let rules = try #require(try JSONSerialization.jsonObject(with: data) as? [[String: [String: String]]])
    let pattern = try #require(rules.last?["trigger"]?["url-filter"])
    let regex = try NSRegularExpression(pattern: pattern)
    func allowed(_ url: String) -> Bool {
        regex.firstMatch(in: url, range: NSRange(url.startIndex..., in: url)) != nil
    }
    #expect(rules.first?["action"]?["type"] == "block")
    #expect(allowed(file.absoluteString))
    #expect(allowed(file.deletingLastPathComponent().appending(path: "image.png").absoluteString))
    #expect(!allowed("file:///Users/someone/Documents/secret.png"))
    #expect(!allowed("file:///tmp/MarfaxBrowser/Quick%20Look/42/A1B2/image.png"))
    #expect(!allowed("https://example.com/pixel.gif"))
}
