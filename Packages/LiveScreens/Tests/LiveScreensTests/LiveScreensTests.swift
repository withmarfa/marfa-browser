import AppKit
import BrowserCore
import Foundation
import ItemEditor
import Marfa
import MarfaConnection
import SwiftUI
import TestSupport
import Testing

@testable import BrowserShell

/// Draws the browser's real screens from a real test Marfa to pictures, with no window on the screen.
///
/// It runs only when the environment names a Marfa and a folder, and it only reads: it never deletes, tags or saves.
///
///     MARFA_API_URL=... MARFA_API_KEY=... BROWSER_LIVE_RENDER_DIR=/path/to/folder \
///       swift test --disable-keychain --package-path Packages/LiveScreens
///
/// `BROWSER_LIVE_STORE` names a folder to keep the working copy in between runs, so a second run does not fill it again.
/// Each screen is drawn at the size of its window under the bar, light and dark. The bar, the window's search field and
/// the glass are the system's, and are checked in the app.
@Suite(.enabled(if: LiveEnvironment.isSet), .serialized)
@MainActor struct LiveScreensTests {
    @Test func drawsEveryScreen() async throws {
        let environment = try #require(LiveEnvironment())
        let folder = environment.folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var log: [String] = []
        func note(_ line: String) {
            log.append(line)
            FileHandle.standardError.write(Data((line + "\n").utf8))
        }

        let started = ContinuousClock.now
        let connection = try #require(
            try Connection.fromEnvironment(
                environment.variables, stores: StoreLocation(root: environment.store)))
        await connection.open()
        let opened = try #require(connection.opened, "the copy did not open")
        let data = MarfaData(copy: opened.copy, keeper: opened.driver, server: connection.server)
        let backend = MarfaShellBackend(instanceID: opened.instance.id, address: opened.instance.address, data: data)
        note("opened the copy in \(started.duration(to: .now))")

        let filled = ContinuousClock.now
        await data.sync.catchUpNow()
        let overview = data.listing(for: .allItems)
        var waited = 0
        while waited < 1_800 {
            if overview.count > 0, overview.completeness == .complete, !overview.isLoading { break }
            try await Task.sleep(for: .seconds(1))
            waited += 1
        }
        note("copy filled: \(overview.count) items, \(overview.completeness), in \(filled.duration(to: .now))")
        try #require(overview.count > 0, "the copy holds no item")

        let types = try await backend.types()
        note("types: " + types.map(\.id).joined(separator: ", "))
        let world = World(data: data, backend: backend, connection: connection, types: types)

        // What each item page is drawn from: the first item of a type, found by a query, never by reading the list.
        let pages = try await world.pickItems(note: note)

        for scheme in [ColorScheme.light, .dark] {
            let name = scheme == .dark ? "dark" : "light"
            let screens = Screens(world: world, folder: folder, name: name, scheme: scheme, note: note)
            try await screens.drawLists(overview: overview)
            try await screens.drawItems(pages)
            try await screens.drawArchivedItem()
            try await screens.drawOffline()
        }
        try log.joined(separator: "\n").write(to: folder.appending(path: "log.txt"), atomically: true, encoding: .utf8)
        await connection.close()
    }
}

struct LiveEnvironment {
    let variables: [String: String]
    let folder: URL
    let store: URL

    static var isSet: Bool { LiveEnvironment() != nil }

    init?() {
        let variables = ProcessInfo.processInfo.environment
        guard variables["MARFA_API_URL"]?.isEmpty == false, variables["MARFA_API_KEY"]?.isEmpty == false,
            let render = variables["BROWSER_LIVE_RENDER_DIR"], !render.isEmpty
        else { return nil }
        self.variables = variables
        folder = URL(fileURLWithPath: render)
        store =
            variables["BROWSER_LIVE_STORE"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.temporaryDirectory.appending(path: "live-screens-\(UUID().uuidString)")
    }
}

/// The open Marfa, as the app composes it.
@MainActor
struct World {
    let data: MarfaData
    let backend: MarfaShellBackend
    let connection: Connection
    let types: [TypeEntry]

    /// A model over the open Marfa at `place`, built as `AppRoot` builds it.
    func model(at place: Place, source: (any ItemListingSource)? = nil, opening: ItemOpening = .fullPane)
        throws -> ShellModel
    {
        let defaults = try ScratchDefaults.make("live-screens")
        let preferences = AppPreferences(defaults: defaults)
        preferences.itemOpening = opening
        let documents = data.documents
        let unsaved = UnsavedText()
        let navigation = NavigationHub(place: place)
        let services = BrowserServices(
            listings: source ?? data, documents: documents, unsavedText: unsaved,
            navigation: navigation, preferences: preferences,
            commands: CommandCatalog(BrowserCommand.foundation, BrowserShell.commands),
            panes: PaneProviders(editor: {
                ItemEditor.pane(
                    for: $0, heading: $1, documents: documents, unsavedText: unsaved, preferences: preferences,
                    navigation: navigation)
            }),
            instanceHost: connection.opened?.instance.address.host(), shortcut: { $0.defaultShortcut })
        return ShellModel(marfa: MarfaModel(services: services, backend: backend, defaults: defaults))
    }

    /// The first item of each kind of page, or nothing where the Marfa holds none.
    func pickItems(note: (String) -> Void) async throws -> [Picked] {
        let wanted: [(frame: String, match: @Sendable (String) -> Bool)] = [
            ("K04-note", { $0 == "core.note" }), ("K05-bookmark", { $0 == "core.bookmark" }),
            ("K06-picture", { $0 == "core.file.image" || $0.hasSuffix(".image") }),
            ("A05-task", { $0 == "core.task" }), ("A04-person", { $0 == "core.person" || $0.hasSuffix(".person") }),
            ("A04c-company", { $0 == "core.company" || $0.hasSuffix(".company") || $0.hasSuffix(".organisation") }),
            ("A02-pdf", { $0.hasSuffix(".pdf") }), ("A02x-file-not-pdf", { $0 == "core.file" }),
            ("A12-webpage", { $0.hasSuffix(".webpage") }),
            ("A03-audio", { $0.hasSuffix(".audio") }), ("A11-video", { $0.hasSuffix(".video") }),
            ("K08-conversation", { $0.hasSuffix("conversation") || $0.hasSuffix(".chat") }),
            ("A01-collection", { $0 == BarPlace.collectionType }),
        ]
        var picked: [Picked] = []
        for (frame, match) in wanted {
            guard let type = types.first(where: { match($0.id) }) else {
                note("no type for \(frame)")
                continue
            }
            let listing = data.listing(for: .type(type.id))
            for _ in 0..<40 where listing.count == 0 && (listing.isLoading || listing.completeness != .complete) {
                try await Task.sleep(for: .milliseconds(250))
            }
            listing.prefetch(0..<min(listing.count, 20))
            try await Task.sleep(for: .milliseconds(300))
            let rows = (0..<min(listing.count, 20)).compactMap { listing.row(at: $0) }
            let row = rows.first { $0.title?.isEmpty == false } ?? rows.first
            guard let row else {
                note("no item of \(type.id) for \(frame)")
                continue
            }
            note("\(frame): \(type.id) \(row.id) (\(listing.count) of the type)")
            picked.append(Picked(frame: frame, itemID: row.id, type: type.id))
        }
        return picked
    }
}

struct Picked {
    let frame: String
    let itemID: String
    let type: String
}

/// A listing that says the copy is offline, over what the real copy holds.
@MainActor
final class OfflineSource: ItemListingSource {
    let inner: any ItemListingSource
    init(_ inner: any ItemListingSource) { self.inner = inner }
    func listing(for query: ItemQuery) -> any ItemListing { OfflineListing(inner.listing(for: query)) }
    func listing(for place: Place, narrowedBy query: ItemQuery) -> any ItemListing {
        OfflineListing(inner.listing(for: place, narrowedBy: query))
    }
}

@MainActor @Observable
final class OfflineListing: ItemListing {
    let base: any ItemListing
    init(_ base: any ItemListing) { self.base = base }
    var query: ItemQuery { base.query }
    var count: Int { base.count }
    var completeness: Completeness { base.completeness }
    var isLoading: Bool { base.isLoading }
    var error: (any Error)? { base.error }
    var connection: CopyConnection { .offline(.network(message: "away")) }
    func id(at index: Int) -> String? { base.id(at: index) }
    func row(at index: Int) -> ItemRow? { base.row(at: index) }
    func version(at index: Int) -> Int64? { base.version(at: index) }
    var hasMore: Bool { base.hasMore }
    func prefetch(_ visible: Range<Int>) { base.prefetch(visible) }
    func change(to query: ItemQuery) { base.change(to: query) }
    func refresh() async { await base.refresh() }
}

@MainActor
final class WindowKeeper {
    private var windows: [NSWindow] = []
    func append(_ window: NSWindow) { windows.append(window) }
}

@MainActor
struct Screens {
    let world: World
    let folder: URL
    let name: String
    let scheme: ColorScheme
    let note: (String) -> Void
    /// Keeps each window alive until the test ends.
    private let windows = WindowKeeper()
    static let size = NSSize(width: 1440, height: 848)

    func drawLists(overview: any ItemListing) async throws {
        try await draw("K01-Home", at: .home)
        try await draw("K02-Items", at: .allItems, timed: true)
        if let type = world.types.first(where: { $0.id == "core.note" }) {
            try await draw("K02t-Type-List", at: .type(type.id))
        }
        try await draw(
            "K03-Gallery", at: .allItems,
            change: { $0.page.display = .gallery },
            after: { model in
                for index in 2...4 {
                    if let id = model.page.listing?.id(at: index) { model.page.selection.toggle(id, at: index) }
                }
            })
        for (frame, type) in [
            ("K03h-Highlights", "core.highlight"), ("K03i-Pictures", "core.file.image"), ("K03n-Notes", "core.note"),
        ]
        where world.types.contains(where: { $0.id == type }) {
            try await draw(frame, at: .type(type), change: { $0.page.display = .gallery })
        }
        if let view = try await world.backend.views().views.first {
            try await draw("K13-View", at: .view(view.id))
        } else {
            note("no saved view in the Marfa for K13")
        }
        try await draw("K14-Collections", at: .type(BarPlace.collectionType))
        try await draw("K15-Bin", at: .bin)
        try await draw("N7-Empty-List", at: .tag("nothing-has-this-tag"))
        try await draw(
            "N11-Archived", at: .allItems,
            change: { model in
                var narrowing = model.page.narrowing
                narrowing.archived = .show
                model.page.setNarrowing(narrowing)
            })
        try await draw(
            "N2-Not-Here-Yet", at: .allItems,
            change: { $0.navigation.open("01a00000-0000-7000-8000-000000000000", as: .fullPane) })
    }

    /// The first archived item, drawn as an open page, or nothing where the Marfa holds none.
    func drawArchivedItem() async throws {
        let model = try world.model(at: .allItems)
        await model.marfa.catalog.read()
        var narrowing = model.page.narrowing
        narrowing.archived = .only
        model.page.setNarrowing(narrowing)
        model.sync()
        guard let listing = model.page.listing else { return }
        listing.prefetch(0..<min(max(listing.count, 1), 20))
        try await Task.sleep(for: .seconds(2))
        guard let row = (0..<min(listing.count, 20)).compactMap({ listing.row(at: $0) }).first else {
            note("no archived item in the Marfa for N11b")
            return
        }
        try await draw(
            "N11b-Archived-Item", at: .home, patience: 8,
            change: { $0.navigation.open(row.id, as: .fullPane) }, after: { $0.sheets.infoPanelShown = true })
    }

    func drawItems(_ pages: [Picked]) async throws {
        for page in pages {
            if page.frame == "A01-collection" {
                try await draw("A01-Collection-Open", at: .collection(page.itemID))
                // Each picture has its own settings, so the visit is recorded as opening the page records it.
                try await draw(
                    "K14-Collections-Recent", at: .type(BarPlace.collectionType),
                    change: { $0.marfa.recent.record(page.itemID) })
                continue
            }
            let beside = page.frame == "K06-picture"
            var size = Self.size
            if page.frame == "K05-bookmark" { size = NSSize(width: 1040, height: 700) }
            if beside { size = NSSize(width: 1728, height: 948) }
            let place: Place = beside ? .allItems : .home
            try await draw(
                page.frame, at: place, size: size, opening: beside ? .besideList : .fullPane, patience: 8,
                change: { $0.navigation.open(page.itemID, as: beside ? .besideList : .fullPane) },
                after: { if page.frame != "K05-bookmark" { $0.sheets.infoPanelShown = true } })
        }
    }

    func drawOffline() async throws {
        let source = OfflineSource(world.data)
        let model = try world.model(at: .home, source: source)
        await model.marfa.catalog.read()
        model.sync()
        let host = makeHost(PageView(model: model, homeAttention: { AnyView(EmptyView()) }), Self.size)
        try await settle(host, seconds: 3)
        try write(host, "V5b-Offline")
    }

    private func draw(
        _ frame: String, at place: Place, size: NSSize = Screens.size, opening: ItemOpening = .fullPane,
        timed: Bool = false, patience: Int = 3, change: (ShellModel) -> Void = { _ in },
        after: (ShellModel) -> Void = { _ in }
    ) async throws {
        let started = ContinuousClock.now
        let model = try world.model(at: place, opening: opening)
        await model.marfa.catalog.read()
        model.sync()
        change(model)
        model.sync()
        if let listing = model.page.listing { listing.prefetch(0..<min(max(listing.count, 60), 60)) }
        if timed, let listing = model.page.listing {
            while listing.row(at: 0) == nil, started.duration(to: .now) < .seconds(30) {
                try await Task.sleep(for: .milliseconds(5))
            }
            note("\(frame) \(name): first row of \(listing.count) read after \(started.duration(to: .now))")
        }
        let host = makeHost(PageView(model: model, homeAttention: { AnyView(EmptyView()) }), size)
        try await settle(host, seconds: 1)
        after(model)
        try await settle(host, seconds: patience)
        let drawn = ContinuousClock.now
        try write(host, frame)
        if timed { note("\(frame) \(name): drawn in \(drawn.duration(to: .now))") }
    }

    /// A pause, not a wait: lets the window run for `seconds`, so that the lists read the rows on screen and files and
    /// pictures load.
    private func settle(_ host: NSHostingView<some View>, seconds: Int) async throws {
        for _ in 0..<(seconds * 5) {
            try await Task.sleep(for: .milliseconds(200))
            host.layoutSubtreeIfNeeded()
        }
    }

    private func makeHost(_ view: some View, _ size: NSSize) -> NSHostingView<some View> {
        let host = NSHostingView(
            rootView: view.frame(width: size.width, height: size.height)
                .environment(\.colorScheme, scheme).environment(\.controlActiveState, .key)
                .environment(\.locale, Locale(identifier: "en_GB")))
        host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        host.frame = NSRect(origin: .zero, size: size)
        // A window that is never ordered onto the screen, so that the system's own controls draw.
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = host
        windows.append(window)
        host.layoutSubtreeIfNeeded()
        return host
    }

    private func write(_ host: NSView, _ frame: String) throws {
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try #require(bitmap.representation(using: .png, properties: [:]))
            .write(to: folder.appending(path: "\(frame) app \(name).png"))
    }
}
