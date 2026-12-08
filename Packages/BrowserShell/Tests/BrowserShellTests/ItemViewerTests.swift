import BrowserCore
import Foundation
import Network
import Testing
import WebKit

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
    let rules = try savedPageRules(WebPageViewer.rules(for: file))
    #expect(rules.count == 2, "No picture from a website loads unless the setting allows it.")
    let pattern = try #require((rules.last?["trigger"] as? [String: Any])?["url-filter"] as? String)
    let regex = try NSRegularExpression(pattern: pattern)
    func allowed(_ url: String) -> Bool {
        regex.firstMatch(in: url, range: NSRange(url.startIndex..., in: url)) != nil
    }
    #expect((rules.first?["action"] as? [String: String])?["type"] == "block")
    #expect(allowed(file.absoluteString))
    #expect(allowed(file.deletingLastPathComponent().appending(path: "image.png").absoluteString))
    #expect(!allowed("file:///Users/someone/Documents/secret.png"))
    #expect(!allowed("file:///tmp/MarfaxBrowser/Quick%20Look/42/A1B2/image.png"))
    #expect(!allowed("https://example.com/pixel.gif"))
}

@MainActor @Test func picturesFromWebsitesLoadOnlyAsPicturesAndOnlyWhenAllowed() throws {
    let file = URL(filePath: "/tmp/Marfa.Browser/Quick Look/42/A1B2/Page.html")
    let rules = try savedPageRules(WebPageViewer.rules(for: file, webPictures: true))
    #expect(rules.count == 3)
    let trigger = try #require(rules.last?["trigger"] as? [String: Any])
    #expect(trigger["resource-type"] as? [String] == ["image"], "A script, a style sheet or a frame stays blocked.")
    #expect((rules.last?["action"] as? [String: String])?["type"] == "ignore-previous-rules")
    let regex = try NSRegularExpression(pattern: try #require(trigger["url-filter"] as? String))
    func matches(_ url: String) -> Bool {
        regex.firstMatch(in: url, range: NSRange(url.startIndex..., in: url)) != nil
    }
    #expect(matches("https://example.com/photo.jpg") && matches("http://example.com/photo.jpg"))
    #expect(!matches("file:///Users/someone/Documents/secret.png"))
    #expect(!matches("data:image/png;base64,AAAA"))
}

/// WebKit compiles both rule lists, so a saved page never falls back to loading no file at all.
@MainActor @Test func webKitCompilesTheRulesOfASavedPage() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "SavedPageRules-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try #require(WKContentRuleListStore(url: folder))
    let file = folder.appending(path: "Page.html")
    for (identifier, webPictures) in [("saved-page", false), ("saved-page-web-pictures", true)] {
        _ = try await store.compileContentRuleList(
            forIdentifier: identifier, encodedContentRuleList: WebPageViewer.rules(for: file, webPictures: webPictures))
    }
}

/// The notice that offers to load pictures from websites shows only for a page that has some.
@MainActor
@Test(arguments: [
    ("<img src=\"https://example.com/a.jpg\">", true),
    ("<img src=\"photo.jpg\" srcset=\"photo.jpg 1x, https://example.com/a@2x.jpg 2x\">", true),
    ("<picture><source srcset=\"https://example.com/a.webp\"><img src=\"a.jpg\"></picture>", true),
    ("<div style=\"background: url('https://example.com/a.png')\"></div>", true),
    ("<base href=\"https://example.com/\"><img src=\"a.jpg\">", true),
    ("<style>body { background: url('https://example.com/a.png') }</style>", true),
    ("<style>p::before { content: ''; background-image: url('https://example.com/a.png') }</style><p>Text</p>", true),
    ("<video poster=\"https://example.com/a.jpg\"></video>", true),
    ("<input type=\"image\" src=\"https://example.com/a.png\">", true),
    ("<svg><image href=\"https://example.com/a.png\" width=\"1\" height=\"1\"/></svg>", true),
    ("<style>body { background: url('own.png') }</style>", false),
    ("<img src=\"photo.jpg\"><p>https://example.com is a site</p>", false),
    ("<p>No pictures</p>", false),
])
func aPageSaysWhetherItHasPicturesFromWebsites(html: String, expected: Bool) async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "SavedPage-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appending(path: "Page.html")
    try Data("<!doctype html><html><head></head><body>\(html)</body></html>".utf8).write(to: file)
    var configuration = WebPage.Configuration()
    configuration.defaultNavigationPreferences.allowsContentJavaScript = false
    configuration.websiteDataStore = .nonPersistent()
    let store = try #require(WKContentRuleListStore(url: folder.appending(path: "Rules")))
    let rules = try await store.compileContentRuleList(
        forIdentifier: "saved-page", encodedContentRuleList: WebPageViewer.rules(for: file))
    configuration.userContentController.add(try #require(rules))
    let page = WebPage(configuration: configuration, navigationDecider: SavedPageNavigation(file: file))
    for try await _ in page.load(URLRequest(url: file)) {}
    let found = try await page.callJavaScript(WebPageViewer.findsWebPictures, contentWorld: .defaultClient) as? Bool
    #expect(found == expected)
}

/// A saved page with pictures, a style sheet and a frame on a website, and a picture beside its own copy: the website's
/// pictures load only when the rules allow them, its style sheet and frame never do, and the page's own picture always
/// loads.
@MainActor @Test(arguments: [false, true])
func aPictureFromAWebsiteLoadsOnlyWhenAllowed(webPictures: Bool) async throws {
    let server = try await PictureServer.start()
    defer { server.stop() }
    let folder = FileManager.default.temporaryDirectory.appending(path: "SavedPage-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try PictureServer.png.write(to: folder.appending(path: "own.png"))
    let file = folder.appending(path: "Page.html")
    let site = "http://127.0.0.1:\(server.port)"
    let html = """
        <link rel="stylesheet" href="\(site)/style.css"><style>body { background: url("\(site)/b.png") }</style>
        <img id=web src="\(site)/a.png"><img id=own src="own.png"><iframe src="\(site)/frame"></iframe>
        """
    try Data(html.utf8).write(to: file)
    var configuration = WebPage.Configuration()
    configuration.defaultNavigationPreferences.allowsContentJavaScript = false
    configuration.websiteDataStore = .nonPersistent()
    let store = try #require(WKContentRuleListStore(url: folder.appending(path: "Rules")))
    let rules = try await store.compileContentRuleList(
        forIdentifier: "saved-page", encodedContentRuleList: WebPageViewer.rules(for: file, webPictures: webPictures))
    configuration.userContentController.add(try #require(rules))
    let page = WebPage(configuration: configuration, navigationDecider: SavedPageNavigation(file: file))
    for try await _ in page.load(URLRequest(url: file)) {}
    func width(_ id: String) async throws -> Int? {
        try await page.callJavaScript(
            "return document.getElementById(id).naturalWidth", arguments: ["id": id], contentWorld: .defaultClient)
            as? Int
    }
    #expect(try await width("own") == 1, "The page's own copy of a file always loads.")
    #expect(try await width("web") == (webPictures ? 1 : 0))
    #expect(
        Set(server.paths) == (webPictures ? ["/a.png", "/b.png"] : []),
        "Only pictures reach the website, and only when allowed: never a style sheet or a frame.")
}

/// Serves one 1 by 1 PNG over HTTP on this Mac for every request, and keeps the path of each.
@MainActor
private final class PictureServer {
    nonisolated static let png =
        Data(
            base64Encoded:
                "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
        ) ?? Data()
    private let listener: NWListener
    /// The path of each request it answered.
    private(set) var paths: [String] = []
    var port: UInt16 { listener.port?.rawValue ?? 0 }

    private init(listener: NWListener) { self.listener = listener }

    static func start() async throws -> PictureServer {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let server = PictureServer(listener: try NWListener(using: parameters))
        server.listener.newConnectionHandler = { connection in
            connection.start(queue: .main)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, _, _ in
                let request = String(decoding: data ?? Data(), as: UTF8.self)
                let path = request.split(separator: " ").dropFirst().first.map(String.init) ?? ""
                MainActor.assumeIsolated { server.paths.append(path) }
                let head =
                    "HTTP/1.1 200 OK\r\nContent-Type: image/png\r\nContent-Length: \(png.count)\r\n"
                    + "Connection: close\r\n\r\n"
                connection.send(
                    content: Data(head.utf8) + png, completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        await withCheckedContinuation { (ready: CheckedContinuation<Void, Never>) in
            server.listener.stateUpdateHandler = { state in
                if case .ready = state { ready.resume() }
            }
            server.listener.start(queue: .main)
        }
        server.listener.stateUpdateHandler = nil
        return server
    }

    func stop() { listener.cancel() }
}

private func savedPageRules(_ json: String) throws -> [[String: Any]] {
    let data = try #require(json.data(using: .utf8))
    return try #require(try JSONSerialization.jsonObject(with: data) as? [[String: Any]])
}
