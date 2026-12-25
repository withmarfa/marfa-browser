import AppKit
import BrowserCore
import BrowserDesign
import SwiftUI
import TestSupport
import Testing

import enum Marfa.Completeness
import enum Marfa.ItemState
import enum Marfa.JSONValue
import struct Marfa.SearchExcerpt
import enum Marfa.StatusGroup
import enum Marfa.Tier

@testable import BrowserShell

/// Draws each page of the shell with made-up items to a picture, with no window on the screen, so a page can be put
/// beside its design from the command line.
///
/// It runs only when `BROWSER_SHELL_RENDER_DIR` names a folder to write to:
///
///     BROWSER_SHELL_RENDER_DIR=/tmp/shell swift test --disable-keychain --filter ShellRenderTests
///
/// Each page is drawn in a 1440 by 900 window with the Standard bar, as the design draws it. The window's own buttons,
/// the Native bar and the glass are the system's, and are checked in the app.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["BROWSER_SHELL_RENDER_DIR"] != nil))
@MainActor struct ShellRenderTests {
    static let size = NSSize(width: 1440, height: 900)

    @Test(arguments: [ColorScheme.light, .dark])
    func drawsEveryPage(colorScheme: ColorScheme) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_SHELL_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"

        try await draw("K01-Home", at: .home, folder: folder, name: name, colorScheme: colorScheme)
        try await draw("K01-Home-Filling", at: .home, folder: folder, name: name, colorScheme: colorScheme) {
            ($0.marfa.overview as? FakeListing)?.completeness = .partial
        }
        try await draw("K02-Items", at: .allItems, folder: folder, name: name, colorScheme: colorScheme)
        try await draw("K02c-Items-Columns", at: .allItems, folder: folder, name: name, colorScheme: colorScheme) {
            $0.page.setLayout(ListLayout(columns: ListColumn.allCases, showsColumnLabels: true, groupsByDay: true))
        }
        try await draw("K02-Items-Attachments", at: .feed, folder: folder, name: name, colorScheme: colorScheme) {
            var narrowing = $0.page.narrowing
            narrowing.showsParts = true
            $0.page.setNarrowing(narrowing)
        }
        try await draw("K02-Items-Filtered", at: .allItems, folder: folder, name: name, colorScheme: colorScheme) {
            var narrowing = $0.page.narrowing
            narrowing.tags = ["lisbon"]
            narrowing.tier = .feed
            $0.page.setNarrowing(narrowing)
        }
        try await draw("N11-Archived", at: .allItems, folder: folder, name: name, colorScheme: colorScheme) {
            var narrowing = $0.page.narrowing
            narrowing.archived = .show
            $0.page.setNarrowing(narrowing)
        }
        try await draw("N11-Archived-Only", at: .allItems, folder: folder, name: name, colorScheme: colorScheme) {
            var narrowing = $0.page.narrowing
            narrowing.archived = .only
            $0.page.setNarrowing(narrowing)
        }
        try await draw("K03-Gallery", at: .allItems, folder: folder, name: name, colorScheme: colorScheme) {
            $0.page.display = .gallery
            $0.page.selection.select(only: "a2", at: 2)
        }
        // A narrow window shows fewer cards across, each as wide as a task's date needs.
        try await draw(
            "K03-Gallery-Narrow", at: .allItems, folder: folder, name: name, colorScheme: colorScheme,
            size: NSSize(width: 760, height: 900)
        ) {
            $0.page.display = .gallery
        }
        try await draw("K13-View", at: .view("v1"), folder: folder, name: name, colorScheme: colorScheme)
        try await draw(
            "K02-Items-Last-Activity", at: .allItems, folder: folder, name: name, colorScheme: colorScheme
        ) {
            var narrowing = $0.page.narrowing
            narrowing.sort = .lastActivity
            $0.page.setNarrowing(narrowing)
            $0.page.setLayout(ListLayout(columns: ListColumn.allCases, showsColumnLabels: true, groupsByDay: true))
        }
        try await draw(
            "K14-Collections", at: .type(BarPlace.collectionType), folder: folder, name: name,
            colorScheme: colorScheme
        ) {
            for id in ["c3", "c1", "c2"] { $0.marfa.recent.record(id) }
        }
        try await draw(
            "K14-Collections-No-Recent", at: .type(BarPlace.collectionType), folder: folder, name: name,
            colorScheme: colorScheme)
        try await draw(
            "A01-Collection-Open", at: .collection("c2"), folder: folder, name: name, colorScheme: colorScheme)
        try await draw(
            "A01-Collection-Plain", at: .collection("c3"), folder: folder, name: name, colorScheme: colorScheme)
        try await draw(
            "A01-Collection-Empty", at: .collection("c5"), folder: folder, name: name, colorScheme: colorScheme)
        try await draw("K15-Bin", at: .bin, folder: folder, name: name, colorScheme: colorScheme) {
            $0.page.selection.select(only: "t1", at: 1)
        }
        try await draw(
            "A09-Empty-Home", at: .home, world: [], folder: folder, name: name, colorScheme: colorScheme)
        try await draw("N7-Empty-List", at: .tag("nothing"), folder: folder, name: name, colorScheme: colorScheme)
    }

    /// Home in a window too short for it, where the page scrolls above the line at its foot.
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsAShortWindow(colorScheme: ColorScheme) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_SHELL_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"
        let short = NSSize(width: 900, height: 450)
        try await draw("K01-Home-Short", at: .home, folder: folder, name: name, colorScheme: colorScheme, size: short)
        try await draw(
            "A09-Empty-Home-Short", at: .home, world: [], folder: folder, name: name, colorScheme: colorScheme,
            size: short)
    }

    /// A list while it holds no row: narrowed to nothing, loading, failed, an empty Bin and Marfa, and Views and
    /// Collections with none.
    ///
    /// The spinner of a long read does not draw in a window that is never shown.
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsTheStatesOfAList(colorScheme: ColorScheme) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_SHELL_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"
        try await draw(
            "L02-Nothing-Matches", at: .allItems, folder: folder, name: name, colorScheme: colorScheme
        ) {
            var narrowing = $0.page.narrowing
            narrowing.tags = ["database"]
            $0.page.setNarrowing(narrowing)
        }
        try await draw("L02-Loading", at: .tag("nothing"), folder: folder, name: name, colorScheme: colorScheme) {
            ($0.page.listing as? FakeListing)?.isLoading = true
        }
        try await draw(
            "L02-View-Loading", at: .view("v1"), folder: folder, name: name, colorScheme: colorScheme,
            readsView: false)
        try await draw("L02-Failed", at: .tag("nothing"), folder: folder, name: name, colorScheme: colorScheme) {
            ($0.page.listing as? FakeListing)?.error = RenderFailure()
        }
        try await draw(
            "L02-Empty-Bin", at: .bin, world: RenderWorld.rows.filter { $0.state != .trashed }, folder: folder,
            name: name, colorScheme: colorScheme)
        try await draw(
            "L02-Empty-Marfa-List", at: .allItems, world: [], folder: folder, name: name, colorScheme: colorScheme)
        try await draw("L02-No-Views", at: .views, folder: folder, name: name, colorScheme: colorScheme, views: [])
        try await draw(
            "L02-No-Collections", at: .type(BarPlace.collectionType),
            world: RenderWorld.rows.filter { $0.type != BarPlace.collectionType }, folder: folder, name: name,
            colorScheme: colorScheme)
        try await draw(
            "L02-No-Archived-Collections", at: .type(BarPlace.collectionType),
            world: RenderWorld.rows.filter { $0.type != BarPlace.collectionType }, folder: folder, name: name,
            colorScheme: colorScheme
        ) {
            var narrowing = $0.page.narrowing
            narrowing.archived = .only
            $0.page.setNarrowing(narrowing)
        }
    }

    /// A view, a collection, the Bin, and Views and Collections with none, in a narrow window.
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsNarrowPlaces(colorScheme: ColorScheme) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_SHELL_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"
        let narrow = NSSize(width: 820, height: 600)
        try await draw("K13n-View", at: .view("v1"), folder: folder, name: name, colorScheme: colorScheme, size: narrow)
        try await draw(
            "A01n-Collection", at: .collection("c1"), folder: folder, name: name, colorScheme: colorScheme,
            size: narrow)
        try await draw("K15n-Bin", at: .bin, folder: folder, name: name, colorScheme: colorScheme, size: narrow)
        try await draw(
            "L02n-No-Views", at: .views, folder: folder, name: name, colorScheme: colorScheme, size: narrow, views: [])
        try await draw(
            "L02n-No-Collections", at: .type(BarPlace.collectionType),
            world: RenderWorld.rows.filter { $0.type != BarPlace.collectionType }, folder: folder, name: name,
            colorScheme: colorScheme, size: narrow)
    }

    /// A list folded beside an open item, with rows selected so the selection bar floats over its foot.
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsAListBesideAnItem(colorScheme: ColorScheme) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_SHELL_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"
        try await draw("L10-Items-Beside-Item", at: .allItems, folder: folder, name: name, colorScheme: colorScheme) {
            $0.services.preferences.itemOpening = .besideList
            $0.page.selection.select(only: "a2", at: 2)
            $0.open("a2")
        }
    }

    /// A list in a narrow window, where the columns give way to the name.
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsANarrowList(colorScheme: ColorScheme) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_SHELL_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"
        try await draw(
            "K02n-Items-Narrow", at: .allItems, folder: folder, name: name, colorScheme: colorScheme,
            size: NSSize(width: 800, height: 700)
        ) {
            $0.page.setLayout(ListLayout(columns: ListColumn.allCases, showsColumnLabels: true, groupsByDay: true))
        }
    }

    /// The bar on a deep tint, where its words turn white, and in a narrow window, where the places fold into one menu.
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsTheBar(colorScheme: ColorScheme) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_SHELL_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"
        try await draw("F10-Bar-Navy", at: .allItems, folder: folder, name: name, colorScheme: colorScheme, tint: .navy)
        try await draw(
            "F10-Bar-Narrow", at: .view("v1"), folder: folder, name: name, colorScheme: colorScheme,
            size: NSSize(width: 820, height: 600))
        try await draw(
            "F10-Bar-Your-Marfa", at: .yourMarfa(.overview), folder: folder, name: name, colorScheme: colorScheme)
    }

    /// Your Marfa with its list at the left and a section's page beside it, in light and dark.
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsYourMarfaWithItsList(colorScheme: ColorScheme) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_SHELL_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"
        let places = [
            YourMarfaPlace(.overview, title: "Overview", group: .overview, symbol: nil),
            YourMarfaPlace(.types, title: "Types", group: .whatItHolds, symbol: "cube"),
            YourMarfaPlace(.tags, title: "Tags", group: .whatItHolds, symbol: "tag"),
            YourMarfaPlace(.hosts, title: "Hosts", group: .whatConnects, symbol: "server.rack"),
            YourMarfaPlace(.keys, title: "Keys", group: .whoGetsIn, symbol: "key"),
            YourMarfaPlace(.backups, title: "Backups", group: .howItRuns, symbol: "externaldrive"),
        ]
        let panes = PaneProviders(
            yourMarfa: { section in
                AnyView(
                    PageContainer(.yourMarfa) {
                        EmptyView()
                    } message: {
                        EmptyState(Text(verbatim: section.rawValue), detail: Text(verbatim: "Nothing here yet."))
                    })
            },
            yourMarfaPlaces: places)
        try await draw(
            "K20-Your-Marfa-List", at: .yourMarfa(.types), folder: folder, name: name, colorScheme: colorScheme,
            panes: panes)
    }

    /// The window before its Marfa opens: opening (an empty sheet until the spinner's delay passes), no Marfa open and
    /// out of reach, on the desk with the bar dimmed.
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsTheUnopenedWindow(colorScheme: ColorScheme) throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_SHELL_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"
        let address = "marfa.example.com"
        let states: [(String, UnopenedState)] = [
            ("Opening", .opening(address)),
            ("Not-Open", .notOpen {}),
            (
                "Unreachable",
                .unreachable(
                    address, reason: "request to https://marfa.example.com failed: the connection was refused",
                    tryAgain: {}, useDifferent: {})
            ),
        ]
        for (label, state) in states {
            try write(
                UnopenedWindow(title: address) { UnopenedMessage(state) },
                to: folder.appending(path: "N6-Unopened-\(label)-\(name).png"), in: colorScheme,
                size: NSSize(width: 1040, height: 700))
        }
    }

    /// The palette over Items, as the design's frames draw it: on items before and after words are typed, with nothing
    /// found, with Actions open, and on commands with and without an open item.
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsThePalette(colorScheme: ColorScheme) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_SHELL_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"
        let frames: [(String, PaletteMode, String, Bool, String?)] = [
            ("A06-Search-Empty", .items, "", false, nil), ("K09-Search", .items, "lisbon", false, nil),
            ("M05-Palette-Nothing", .items, "azulejo workshop booking", false, nil),
            ("M10-Actions", .items, "lisbon", true, nil), ("A07-Commands-Places", .commands, "", false, nil),
            ("M04-Palette-Commands-Typed", .commands, "new", false, nil),
            ("K10-Commands", .commands, "", false, "a7"),
        ]
        for (frame, mode, words, actions, openItem) in frames {
            let rig = try RenderRig(world: RenderWorld.rows, place: .allItems)
            await rig.marfa.catalog.read()
            rig.model.sync()
            for id in ["a6", "a5", "a3", "a2", "a0"] { rig.marfa.recent.record(id) }
            if let openItem { rig.model.open(openItem, as: .fullPane) }
            if let listing = rig.model.page.listing { listing.prefetch(0..<min(listing.count, 60)) }
            rig.model.openPalette(mode)
            rig.model.paletteHost.palette.type(words)
            try await reach { words.isEmpty || rig.model.paletteHost.palette.foundWords == words }
            if actions { rig.model.paletteHost.toggleActions() }
            try write(
                PageView(model: rig.model, homeAttention: { AnyView(RenderWorld.notices) }).palette(model: rig.model),
                to: folder.appending(path: "\(frame)-\(name).png"), in: colorScheme)
        }
    }

    /// A list with a notice and a selection bar floating over it, as the window stacks them, with Reduce Transparency
    /// and Increase Contrast forced on, in the glass style.
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsTheFloatingBarsUnderAccessibilitySettings(colorScheme: ColorScheme) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_SHELL_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"
        for (label, reduce, contrast) in [
            ("standard", false, ColorSchemeContrast.standard), ("reduce-transparency", true, .standard),
            ("increase-contrast", false, .increased),
        ] {
            let rig = try RenderRig(world: RenderWorld.rows, place: .allItems)
            await rig.marfa.catalog.read()
            rig.model.sync()
            rig.model.page.selection.select(only: "a2", at: 2)
            rig.model.showNotice("Moved 3 items to the bin")
            if let listing = rig.model.page.listing { listing.prefetch(0..<min(listing.count, 60)) }
            let model = rig.model
            let view = GlassEffectContainer {
                PageView(model: model, homeAttention: { AnyView(RenderWorld.notices) })
                    .safeAreaBar(edge: .bottom, spacing: 0) { NoticeBar(model: model) }
            }
            .environment(\.interfaceStyle, .glass)
            .environment(\.reduceTransparencyOverride, reduce)
            try write(
                view, to: folder.appending(path: "L01-Notice-Selection-\(label)-\(name).png"), in: colorScheme,
                increasedContrast: contrast == .increased)
            model.dismissNotice()
        }
    }

    @Test(arguments: [ColorScheme.light, .dark], InterfaceStyle.allCases)
    func drawsAudioControls(colorScheme: ColorScheme, style: InterfaceStyle) async throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_SHELL_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let sound = folder.appending(path: "\(UUID().uuidString).wav")
        try WaveformLevelsTests.tone(seconds: 2, loudFirstHalf: true).write(to: sound)
        defer { try? FileManager.default.removeItem(at: sound) }
        let playback = Playback(url: sound)
        let levels = try #require(await WaveformLevels.read(sound))
        playback.seek(to: 1)
        let gallery = VStack(spacing: Spacing.step16) {
            PlayBar(playback: playback, levels: levels, isFolded: .constant(false))
            PlayBar(playback: playback, levels: [], isFolded: .constant(false))
            PlayBar(playback: playback, levels: levels, isFolded: .constant(true))
        }
        .padding(Spacing.step16)
        .environment(\.interfaceStyle, style)
        let name = "AudioControls-\(style.rawValue)-\(colorScheme == .dark ? "dark" : "light").png"
        try write(gallery, to: folder.appending(path: name), in: colorScheme, size: NSSize(width: 720, height: 220))
    }

    private func draw(
        _ page: String, at place: Place, world: [ItemRow] = RenderWorld.rows, folder: URL, name: String,
        colorScheme: ColorScheme, size: NSSize = ShellRenderTests.size, tint: WindowTint = .sky,
        readsView: Bool = true, views: [NamedItem] = RenderBackend.views, panes: PaneProviders = PaneProviders(),
        change: (ShellModel) -> Void = { _ in }
    ) async throws {
        let rig = try RenderRig(world: world, place: place, readsViews: readsView, views: views, panes: panes)
        await rig.marfa.catalog.read()
        rig.model.sync()
        // A view's query is read after the place opens, so the picture waits for it as the window does.
        if readsView, case .view = place {
            try await reach { rig.model.page.listing != nil }
        }
        change(rig.model)
        // The Bin reads its setting as its title appears, which a picture drawn off the screen does not wait for.
        if place == .bin { await rig.model.page.readBinRetention() }
        // The made-up listing keeps its rows when its query changes, so a change of narrowing selects them again.
        if let fake = rig.model.page.listing as? FakeListing { fake.rows = RenderWorld.select(fake.query, from: world) }
        if let listing = rig.model.page.listing { listing.prefetch(0..<min(listing.count, 60)) }
        await readWhatTheCardsShow(rig.model)
        try write(
            PageView(model: rig.model, homeAttention: { AnyView(RenderWorld.notices) }).environment(\.windowTint, tint),
            to: folder.appending(path: "\(page)-\(name).png"), in: colorScheme, size: size)
    }

    /// Reads what the cards and the type tabs show, which a window does as its views appear.
    private func readWhatTheCardsShow(_ model: ShellModel) async {
        if let query = model.page.typeCountQuery {
            await model.page.typeCounts.load(query, from: model.backend)
        }
        for listing in [model.page.listing, model.page.homeLibrary].compactMap(\.self) {
            await readPictures(of: (0..<min(listing.count, 60)).compactMap(listing.row), in: model)
        }
    }

    /// Reads the pictures the cards of `rows` show, at each screen scale, for a card `matWidth` wide.
    private func readPictures(
        of rows: [ItemRow], in model: ShellModel, matWidth: CGFloat = 200, dark: Bool = false
    ) async {
        let names = model.marfa.catalog.typeNames
        for row in rows {
            for scale: CGFloat in [1, 2] {
                guard let ask = CardPictureAsk(row, names: names, matWidth: matWidth, scale: scale, dark: dark) else {
                    continue
                }
                _ = await model.cardPictures.picture(for: ask, from: model.backend)
            }
        }
    }

    /// Every face a card draws from more than its row's words: maps, a document's first page, a video's frame, an
    /// image file's picture, a table, a conversation, and collections as stacks.
    @Test(arguments: [ColorScheme.light, .dark], [false, true])
    func drawsCardFaces(colorScheme: ColorScheme, increasedContrast: Bool) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_SHELL_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let rig = try RenderRig(world: CardWorld.rows, place: .home, types: CardWorld.types)
        await rig.marfa.catalog.read()
        await readPictures(
            of: CardWorld.rows, in: rig.model, matWidth: CardWorld.width, dark: colorScheme == .dark)
        let columns = Array(
            repeating: GridItem(.fixed(CardWorld.width), spacing: Spacing.gutter, alignment: .top), count: 4)
        let cards = LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.gutter) {
            ForEach(CardWorld.rows) { row in
                ItemCard(model: rig.model, row: row, time: nil, placement: .grid)
            }
        }
        .padding(Spacing.gutter)
        .background(DesignColor.sheet)
        let name =
            "CardFaces-\(colorScheme == .dark ? "dark" : "light")\(increasedContrast ? "-increased-contrast" : "").png"
        try write(
            cards, to: folder.appending(path: name), in: colorScheme, increasedContrast: increasedContrast, size: nil)
    }

    private func write(
        _ view: some View, to url: URL, in colorScheme: ColorScheme, increasedContrast: Bool = false,
        size: NSSize? = ShellRenderTests.size
    ) throws {
        try OffscreenRender.writeAtEachTextSize(
            to: url, in: colorScheme, increasedContrast: increasedContrast, size: size
        ) { view.interfaceTextSize($0) }
    }

}

private struct RenderFailure: LocalizedError {
    var errorDescription: String? { "The copy could not be read: the disk is full." }
}

/// The made-up Marfa the pages are drawn from.
@MainActor
enum RenderWorld {
    static let now = Date()

    static func at(_ hours: Double) -> Date { now.addingTimeInterval(-hours * 3_600) }

    static let types = [
        TypeEntry(id: "core.note", label: "Note", plural: "Notes", icon: "lucide:file"),
        TypeEntry(id: "core.file", label: "File", plural: "Files", icon: "lucide:file-image", isFile: true),
        TypeEntry(id: "core.bookmark", label: "Bookmark", plural: "Bookmarks", icon: "lucide:bookmark"),
        TypeEntry(id: "core.highlight", label: "Highlight", plural: "Highlights", icon: "lucide:highlighter"),
        TypeEntry(id: "core.task", label: "Task", plural: "Tasks", icon: "lucide:square-check"),
        TypeEntry(id: "core.collection", label: "Collection", plural: "Collections", icon: "lucide:layers"),
        TypeEntry(id: "core.event", label: "Event", plural: "Events", icon: "lucide:calendar"),
    ]

    static let rows: [ItemRow] = withFirstMembers([
        row("a0", "Packing list for Lisbon", "core.note", .library, "Marfa Browser", 0.5),
        row("a1", "beach.png", "core.file", .library, "Lisbon folder", 0.7),
        row(
            "a2", "Chinati Foundation: 100 untitled works in mill aluminum", "core.bookmark", .feed, "Raindrop.io",
            1.2),
        row("a3", "Excerpt from The Death and Life of Great American Cities", "core.highlight", .feed, "Readwise", 2),
        row("a4", "Book flights to Lisbon", "core.task", .feed, "Todoist", 2.5),
        row("e0", "Dentist", "core.event", .library, "Calendar", 4),
        row("a5", "Rows lose their selection after a sync", "core.note", .library, "Claude Code", 30),
        row("a6", "Miso aubergine with sesame rice", "core.note", .library, "ChatGPT", 32),
        row("a7", "Household budget 2026", "core.note", .library, "Marfa Browser", 34),
        row("a8", "azulejos.jpg", "core.file", .library, "Lisbon folder", 36),
        row("a9", "Why small tools last", "core.bookmark", .feed, "RSS", 80),
        row("c1", "Reading list", "core.collection", .library, nil, 90, children: 14),
        row("c2", "Lisbon trip", "core.collection", .library, nil, 100, children: 9),
        row("c3", "Food in Lisbon", "core.collection", .library, nil, 120, children: 6),
        row("c4", "Days out", "core.collection", .library, nil, 130, children: 4),
        row("c5", "Paperwork 2026", "core.collection", .library, nil, 400, children: 0),
        row("r0", "Old flat listings, Rua da Rosa", "core.bookmark", .library, "Raindrop.io", 1.5, state: .archived),
        row(
            "r1", "Questions for the old letting agent", "core.note", .library, "Marfa Browser", 3, state: .archived),
        row("t0", "Old meeting notes", "core.note", .library, nil, 200, state: .trashed),
        row("t1", "screenshot 2026-11-02.png", "core.file", .feed, nil, 300, state: .trashed),
    ])

    /// `rows` with each collection's first member, as a collection's card shows it.
    private static func withFirstMembers(_ rows: [ItemRow]) -> [ItemRow] {
        rows.map { row in
            guard row.type == "core.collection" else { return row }
            var collection = row
            let first = members[row.id]?.first.flatMap { id in rows.first { $0.id == id } }
            collection.card?.member = first.map(CardMember.first) ?? CardMember.none
            return collection
        }
    }

    /// The previews of the made-up items that hold text.
    static let previews: [String: String] = [
        "a0": "Passport, charger, the blue linen shirt, sun cream and the paper tickets for the tram.",
        "a3": "A city's very structure is a form of memory, and streets that look disorderly are doing hidden work.",
        "a5": "Select a row, wait for the next sync, and the selection is gone even though the item is still there.",
        "a6": "Roast the aubergine halves cut side up until soft, then brush with the miso glaze.",
        "a7": "Rent, bills, the train pass and what is left for travel this year.",
        "c1": "Books and long articles to get to",
        "c2": "Everything for the trip",
        "c3": "Where to eat, by neighbourhood",
        "c4": "Sintra, Cascais, Belém",
    ]

    /// What each made-up item's card shows besides its picture.
    static let cards: [String: CardContent] = [
        "a0": CardContent(text: [
            CardBlock(.heading, "Clothes"), CardBlock(.listItem, "The blue linen shirt"),
            CardBlock(.listItem, "Sandals for the tiled streets"), CardBlock(.heading, "Papers"),
            CardBlock(.paragraph, "Passport, charger, sun cream and the paper tickets for the tram."),
        ]),
        "a1": CardContent(mimeType: "image/png"),
        "a3": CardContent(text: [
            CardBlock(
                .paragraph,
                "A city's very structure is a form of memory, and streets that look disorderly are doing hidden work.")
        ]),
        "a4": CardContent(
            text: [CardBlock(.paragraph, "Compare the morning flights from Heathrow and Gatwick before Friday.")],
            status: CardStatus(
                word: "in_progress", group: .inProgress,
                due: CardDue(date: Calendar.current.startOfDay(for: at(24)), precision: .day))),
        "a5": CardContent(text: [
            CardBlock(
                .paragraph,
                "Select a row, wait for the next sync, and the selection is gone even though the item is still there."),
            CardBlock(.paragraph, "It happens in the gallery too."),
        ]),
        "a6": CardContent(text: [
            CardBlock(.heading, "Method"),
            CardBlock(.paragraph, "Roast the aubergine halves cut side up until soft, then brush with the miso glaze."),
        ]),
        "a7": CardContent(text: [CardBlock(.paragraph, "Rent, bills, the train pass and what is left for travel.")]),
        "a8": CardContent(mimeType: "image/jpeg"),
        "e0": CardContent(start: CardStart(date: at(-20), hasTime: true)),
        "r1": CardContent(text: [CardBlock(.paragraph, "Whether the deposit comes back before we move.")]),
        "t1": CardContent(mimeType: "image/png"),
    ]

    /// The items whose cards show a picture.
    static let pictured: Set<String> = ["a1", "a8"]

    /// A made-up picture: a beach for a PNG, tiles for anything else.
    static func picture(of id: String) -> Data? {
        let beach = id == "a1"
        let size = beach ? NSSize(width: 480, height: 320) : NSSize(width: 400, height: 400)
        let image = NSImage(size: size, flipped: false) { rect in
            if beach {
                NSColor(red: 0.55, green: 0.75, blue: 0.9, alpha: 1).setFill()
                rect.fill()
                NSColor(red: 0.93, green: 0.85, blue: 0.68, alpha: 1).setFill()
                NSRect(x: 0, y: 0, width: rect.width, height: rect.height * 0.4).fill()
            } else {
                NSColor(red: 0.85, green: 0.89, blue: 0.95, alpha: 1).setFill()
                rect.fill()
                NSColor(red: 0.16, green: 0.33, blue: 0.65, alpha: 1).setFill()
                for x in stride(from: 50.0, to: rect.width, by: 100) {
                    for y in stride(from: 50.0, to: rect.height, by: 100) {
                        NSBezierPath(ovalIn: NSRect(x: x - 34, y: y - 34, width: 68, height: 68)).fill()
                    }
                }
            }
            return true
        }
        guard let tiff = image.tiffRepresentation else { return nil }
        return NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
    }

    /// A made-up map of streets and a park, in the dark style where `dark`.
    static func map(size: CGSize, dark: Bool) -> Data? {
        png(NSSize(width: size.width * 2, height: size.height * 2)) { rect in
            (dark ? NSColor(white: 0.2, alpha: 1) : NSColor(red: 0.96, green: 0.95, blue: 0.93, alpha: 1)).setFill()
            rect.fill()
            (dark
                ? NSColor(red: 0.16, green: 0.24, blue: 0.18, alpha: 1)
                : NSColor(red: 0.8, green: 0.9, blue: 0.78, alpha: 1)).setFill()
            NSRect(x: rect.width * 0.62, y: rect.height * 0.08, width: rect.width * 0.3, height: rect.height * 0.34)
                .fill()
            (dark ? NSColor(white: 0.36, alpha: 1) : NSColor.white).setStroke()
            for (from, to, width) in [
                (NSPoint(x: 0, y: rect.height * 0.55), NSPoint(x: rect.width, y: rect.height * 0.45), 14.0),
                (NSPoint(x: rect.width * 0.3, y: 0), NSPoint(x: rect.width * 0.42, y: rect.height), 10.0),
                (NSPoint(x: rect.width * 0.7, y: rect.height), NSPoint(x: rect.width, y: rect.height * 0.7), 8.0),
            ] {
                let road = NSBezierPath()
                road.move(to: from)
                road.line(to: to)
                road.lineWidth = width
                road.stroke()
            }
        }
    }

    /// A made-up picture this Mac draws of a file: a page for a PDF, a web page for HTML, a frame for a video and a
    /// photo for an image.
    static func drawn(_ file: CardFile) -> Data? {
        let portrait = file.hash == "pdf" || file.hash == "html"
        return png(portrait ? NSSize(width: 452, height: 640) : NSSize(width: 640, height: 360)) { rect in
            switch file.hash {
            case "pdf", "html":
                NSColor.white.setFill()
                rect.fill()
                if file.hash == "html" {
                    NSColor(red: 0.12, green: 0.3, blue: 0.5, alpha: 1).setFill()
                    NSRect(x: 0, y: rect.height - 70, width: rect.width, height: 70).fill()
                }
                NSColor(white: 0.25, alpha: 1).setFill()
                NSRect(x: 40, y: rect.height - 130, width: rect.width * 0.6, height: 22).fill()
                NSColor(white: 0.72, alpha: 1).setFill()
                for line in 0..<18 {
                    let width = line % 5 == 4 ? rect.width * 0.45 : rect.width - 80
                    NSRect(x: 40, y: rect.height - 180 - CGFloat(line) * 26, width: width, height: 10).fill()
                }
            default:
                let video = file.hash == "video"
                (video
                    ? NSColor(red: 0.98, green: 0.7, blue: 0.4, alpha: 1)
                    : NSColor(red: 0.55, green: 0.75, blue: 0.9, alpha: 1)).setFill()
                rect.fill()
                (video
                    ? NSColor(red: 0.3, green: 0.2, blue: 0.35, alpha: 1)
                    : NSColor(red: 0.93, green: 0.85, blue: 0.68, alpha: 1)).setFill()
                NSRect(x: 0, y: 0, width: rect.width, height: rect.height * 0.35).fill()
            }
        }
    }

    private static func png(_ size: NSSize, draw: @escaping (NSRect) -> Void) -> Data? {
        let image = NSImage(size: size, flipped: false) { rect in
            draw(rect)
            return true
        }
        guard let tiff = image.tiffRepresentation else { return nil }
        return NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
    }

    /// Each nested collection's parent, by the `parent-of` edge from the parent.
    static let parents = ["c3": "c2", "c4": "c2"]

    /// The items in each collection.
    static let members = ["c2": ["a0", "a1", "a4", "a8"], "c1": ["a2", "a9"], "c3": ["a6"]]

    static func row(
        _ id: String, _ title: String, _ type: String, _ tier: Tier, _ source: String?, _ hours: Double,
        state: ItemState = .active, children: Int? = nil
    ) -> ItemRow {
        ItemRow(
            id: id, title: title, type: type, tier: tier, state: state, sourceName: source, created: at(hours),
            updated: at(hours), occurred: at(hours), hasThumbnail: pictured.contains(id), childCount: children,
            preview: previews[id], card: cards[id] ?? CardContent())
    }

    /// The rows a query selects, from what the made-up items carry.
    static func select(_ query: ItemQuery, from world: [ItemRow]) -> [ItemRow] {
        let filters = query.filters
        let states = filters.states ?? [.active]
        return world.filter { row in
            guard states.contains(row.state) else { return false }
            if let tier = filters.tier, row.tier != tier { return false }
            if let types = filters.types, !types.contains(row.type) { return false }
            let tags = filters.tags
            if !tags.isEmpty {
                return tags.allSatisfy { $0 == ItemDetail.favouriteTag || $0 == "lisbon" }
                    && (tags.contains(ItemDetail.favouriteTag) ? ["a0", "c1", "a6", "a7"].contains(row.id) : true)
                    && (tags.contains("lisbon") ? row.title?.contains("Lisbon") == true : true)
            }
            if let filter = filters.filter, filter.hasPrefix("id ") { return filter.contains("\"\(row.id)\"") }
            if let filter = filters.filter, filter.hasPrefix("backref[parent-of] eq ") {
                return parents[row.id].map { filter.hasSuffix("\"\($0)\"") } ?? false
            }
            if let filter = filters.filter, filter.hasPrefix("edge[in-collection] eq ") {
                return members.contains { filter.hasSuffix("\"\($0.key)\"") && $0.value.contains(row.id) }
            }
            return true
        }
    }

    /// What a search for `text` finds among the made-up items: titles that hold it, then previews that do, with the
    /// preview as the excerpt.
    static func found(_ text: String) -> [FoundItem] {
        let active = rows.filter { $0.state == .active }
        func holds(_ value: String?) -> Bool { value?.range(of: text, options: .caseInsensitive) != nil }
        let titled = active.filter { holds($0.title) }
        let inText = active.filter { !holds($0.title) && holds($0.preview) }
        return (titled + inText).map { row in
            FoundItem(
                row: row,
                excerpt: row.preview.map { preview in
                    SearchExcerpt(
                        runs: PaletteResults.marked(preview, [text]).map { .init(text: $0.text, isMatch: $0.isMatch) })
                })
        }
    }

    static var notices: some View {
        EmptyView()
    }
}

/// A source over the made-up items.
@MainActor
final class RenderSource: ItemListingSource {
    let world: [ItemRow]

    init(world: [ItemRow]) { self.world = world }

    func listing(for query: ItemQuery) -> any ItemListing {
        FakeListing(query: query, rows: RenderWorld.select(query, from: world))
    }

    func listing(for place: Place, narrowedBy query: ItemQuery) -> any ItemListing {
        guard place == .bin else { return listing(for: query) }
        return FakeListing(query: query, rows: world.filter { $0.state == .trashed })
    }
}

/// A backend with the made-up types and two saved views, or the views it is given.
@MainActor
final class RenderBackend: ShellBackend {
    let base = FakeBackend()
    var instanceID: String { "render" }
    private let readsViews: Bool
    private let savedViews: [NamedItem]
    private let madeUpTypes: [TypeEntry]

    init(readsViews: Bool = true, views: [NamedItem] = RenderBackend.views, types: [TypeEntry] = RenderWorld.types) {
        self.readsViews = readsViews
        savedViews = views
        madeUpTypes = types
    }

    static let views = [NamedItem(id: "v1", title: "Lisbon trip"), NamedItem(id: "v2", title: "To read")]

    func types() async throws -> [TypeEntry] { madeUpTypes }
    func binRetentionDays() async -> Int? { 60 }
    func binDeletionDates(of itemIDs: [String]) async throws -> [String: Date] { [:] }
    func views() async throws -> SavedViews { SavedViews(savedViews) }
    func query(forView id: String) async -> SavedViewQuery? {
        // A view whose query never arrives, for the picture of one still being read.
        if !readsViews { try? await Task.sleep(for: .seconds(60)) }
        return SavedViewQuery(query: ItemQuery())
    }
    func tags() async throws -> [TagUse] { [TagUse(name: "lisbon", count: 4)] }
    func catalogChanges() -> AsyncStream<CatalogChange> { base.catalogChanges() }
    func webURL(of itemID: String) -> URL? { nil }
    func apply(_ action: ItemAction, to ids: [String]) async -> BatchResult { BatchResult() }
    func deletePreview(of ids: [String], progress: (Int) -> Void) async throws -> DeletePreview {
        try await base.deletePreview(of: ids, progress: progress)
    }
    func delete(_ preview: DeletePreview, progress: (DeleteStep) -> Void) async -> BatchResult { BatchResult() }
    func purgePlan(of shown: [PurgePlan.Item]) async -> PurgePlan { await base.purgePlan(of: shown) }
    func purge(_ plan: PurgePlan) async -> BatchResult { BatchResult() }
    func form(for type: String) async throws -> NewItemForm { NewItemForm() }
    func make(_ draft: NewItemDraft) async throws -> MadeItem { MadeItem(id: "") }
    func addFile(_ file: URL, to collection: String?) async throws -> AddedFile { AddedFile(id: "") }
    func copies(of files: [URL]) async throws -> [FileCopies] { files.map { _ in .notHeld } }
    func saveView(titled title: String, as query: ItemQuery, idempotencyKey: String) async throws -> NamedItem {
        try await base.saveView(titled: title, as: query, idempotencyKey: idempotencyKey)
    }
    func deleteView(_ id: String) async throws { try await base.deleteView(id) }
    func createCollection(titled title: String, id: String) async throws {
        try await base.createCollection(titled: title, id: id)
    }
    func basis(of itemID: String) async throws -> ItemBasis { try await base.basis(of: itemID) }
    func renameCollection(_ id: String, to title: String, at version: Int64) async throws {
        try await base.renameCollection(id, to: title, at: version)
    }
    func addWebAddress(_ address: URL, titled title: String, id: String) async throws {
        try await base.addWebAddress(address, titled: title, id: id)
    }
    func bookmark(holding address: WebAddress) async throws -> NamedItem? {
        try await base.bookmark(holding: address)
    }
    func pageTitle(of address: URL) async -> String? { await base.pageTitle(of: address) }
    func fieldsNeeded(by type: String, for itemID: String) async throws -> [RequiredField] { [] }
    func changeType(of itemID: String, to type: String, supplying fields: [String: String]) async throws {}
    func search(_ text: String, in tier: Tier?, limit: Int) async throws -> [FoundItem] {
        RenderWorld.found(text)
    }
    func search(_ text: String, types: Set<String>, limit: Int) async throws -> [FoundItem] { [] }
    func fileCopy(of itemID: String) async throws -> URL? { nil }
    func thumbnail(of itemID: String) async throws -> ItemThumbnail? {
        RenderWorld.picture(of: itemID).map(ItemThumbnail.init(bytes:))
    }
    func cardMap(of place: CardPlace, size: CGSize, scale: CGFloat, dark: Bool) async -> ItemThumbnail? {
        guard place != CardWorld.unreachable else { return nil }
        return RenderWorld.map(size: size, dark: dark).map(ItemThumbnail.init(bytes:))
    }
    func cardPicture(of file: CardFile, mimeType: String, size: CGSize, scale: CGFloat, download: Bool) async
        -> CardFilePicture
    {
        RenderWorld.drawn(file).map { .made(ItemThumbnail(bytes: $0)) } ?? .none
    }
    func edgeChanges() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
    func typeCounts(for query: ItemQuery) async throws -> [String: Int] {
        RenderWorld.select(query, from: RenderWorld.rows).reduce(into: [:]) { $0[$1.type, default: 0] += 1 }
    }
    func detail(of itemID: String, properties: [String]) async throws -> ItemDetail? { nil }
    func tags(of itemIDs: [String]) async throws -> [String: [String]] { [:] }
    func setProperty(_ name: String, to value: JSONValue?, of itemID: String, readAt version: Int64) async
        -> PropertyWrite
    { .saved }
    func transcriptItem(of recordingID: String) async throws -> String? { nil }
    func messages(of conversationID: String, after cursor: String?, limit: Int) async throws -> MessagePage {
        MessagePage(messages: [])
    }
    func tableRows(of tableID: String, after cursor: String?, limit: Int) async throws -> TablePage {
        TablePage(columns: [], rows: [])
    }
}

/// The model over the made-up Marfa.
@MainActor
struct RenderRig {
    let model: ShellModel
    let marfa: MarfaModel

    init(
        world: [ItemRow], place: Place, changes: any ChangeReading = NoChanges(), host: String? = nil,
        readsViews: Bool = true, views: [NamedItem] = RenderBackend.views, panes: PaneProviders = PaneProviders(),
        types: [TypeEntry] = RenderWorld.types
    ) throws {
        let defaults = try ScratchDefaults.make("shell-render")
        let services = BrowserServices(
            listings: RenderSource(world: world), unsavedText: UnsavedText(),
            navigation: NavigationHub(place: place), preferences: AppPreferences(defaults: defaults),
            commands: CommandCatalog(BrowserCommand.foundation, BrowserShell.commands), panes: panes,
            changes: changes, instanceHost: host, shortcut: { $0.defaultShortcut })
        marfa = MarfaModel(
            services: services, backend: RenderBackend(readsViews: readsViews, views: views, types: types),
            defaults: defaults)
        model = ShellModel(marfa: marfa)
    }
}

/// The made-up items whose cards show a face drawn from more than their words.
@MainActor
enum CardWorld {
    /// The width each card is drawn at.
    static let width: CGFloat = 200

    /// A place Apple Maps cannot draw, as when this Mac is offline.
    static let unreachable = CardPlace(latitude: 51.5, longitude: -0.12)

    static let types =
        RenderWorld.types + [
            TypeEntry(id: "core.entity.place", label: "Place", plural: "Places", icon: "lucide:map-pin"),
            TypeEntry(id: "core.table", label: "Table", plural: "Tables", icon: "lucide:table"),
            TypeEntry(
                id: "core.conversation", label: "Conversation", plural: "Conversations", icon: "lucide:messages-square"),
        ]

    private static let lunch = CardPlace(latitude: 38.7139, longitude: -9.1394)
    private static let market = CardPlace(latitude: 38.7069, longitude: -9.1458)

    private static func row(_ id: String, _ title: String, _ type: String, _ card: CardContent, thumbnail: Bool = false)
        -> ItemRow
    {
        ItemRow(
            id: id, title: title, type: type, tier: .library, state: .active, sourceName: nil, created: RenderWorld.now,
            updated: RenderWorld.now, occurred: RenderWorld.now, hasThumbnail: thumbnail, card: card)
    }

    private static func file(_ hash: String, _ mimeType: String, duration: Double? = nil) -> CardContent {
        CardContent(duration: duration, mimeType: mimeType, file: CardFile(hash: hash, size: 2_000_000))
    }

    private static let start = CardStart(date: RenderWorld.at(-26), hasTime: true)

    private static let photo = row("f1", "tram-28.jpg", "core.file", file("image", "image/jpeg"))
    private static let marketRow = row("p1", "Time Out Market", "core.entity.place", CardContent(place: market))
    private static let note = row(
        "n1", "Sintra by train", "core.note",
        CardContent(text: [
            CardBlock(.heading, "Getting there"),
            CardBlock(.paragraph, "The train from Rossio takes 40 minutes; buy a return at the machines."),
        ]))

    private static let budget = CardTable(
        columns: [.init("Item"), .init("Category"), .init("Amount", isNumber: true), .init("Paid")],
        rows: [
            [.text("Rent"), .text("Home"), .number(1_450), .flag(true)],
            [.text("Train pass"), .text("Travel"), .number(162.4), .flag(true)],
            [.text("Flights"), .text("Travel"), .number(318), .flag(false)],
            [.text("Groceries"), .empty, .number(420), .flag(false)],
        ])

    private static let messages = [
        CardMessage(author: "Ana", text: "Shall we book the tram tour for Saturday?"),
        CardMessage(author: "Ben", text: "Yes, the morning one. I'll pay."),
        CardMessage(author: "Ana", text: "Booked. Meet at Martim Moniz at 9."),
    ]

    static let rows: [ItemRow] = [
        row("e1", "Lunch at Taberna da Rua das Flores", "core.event", CardContent(start: start, place: lunch)),
        marketRow,
        row("e2", "Dentist", "core.event", CardContent(start: start, place: unreachable)),
        row("f2", "Tenancy agreement.pdf", "core.file", file("pdf", "application/pdf")),
        row("f3", "Why small tools last.html", "core.file", file("html", "text/html")),
        row("f4", "Tram 28 at dusk.mov", "core.file", file("video", "video/quicktime", duration: 48)),
        photo,
        row("t1", "Household budget 2026", "core.table", CardContent(rows: .table(budget))),
        row("m1", "Saturday in Lisbon", "core.conversation", CardContent(rows: .messages(messages))),
        withChildren(row("c1", "Lisbon trip", "core.collection", CardContent(member: .first(photo))), 9),
        withChildren(row("c2", "Day trips", "core.collection", CardContent(member: .first(note))), 1),
        withChildren(row("c3", "Places to eat", "core.collection", CardContent(member: .first(marketRow))), 6),
        withChildren(row("c4", "Paperwork 2026", "core.collection", CardContent(member: CardMember.none)), 0),
    ]

    private static func withChildren(_ row: ItemRow, _ count: Int) -> ItemRow {
        var row = row
        row.childCount = count
        return row
    }
}
