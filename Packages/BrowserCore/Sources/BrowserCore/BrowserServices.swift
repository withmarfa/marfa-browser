import Observation
import SwiftUI

/// Where the browser is and where it has been.
///
/// Anything that moves the browser, such as a link, a list or a command, goes through this, so the shell is the only
/// place that decides how a place looks.
@MainActor
@Observable
public final class NavigationHub {
    /// One request to open an item.
    ///
    /// The shell consumes it.
    public struct OpenRequest: Hashable, Sendable {
        public var itemID: String
        /// How to open it, or `nil` for the person's setting.
        public var opening: ItemOpening?

        public init(itemID: String, opening: ItemOpening? = nil) {
            self.itemID = itemID
            self.opening = opening
        }
    }

    public private(set) var place: Place
    /// The item the page of ``place`` shows in place of its list, or `nil` when it shows the list.
    ///
    /// Back and Forward walk it with the places, so an item opened in the full pane is one step of the history.
    public private(set) var openItemID: String?
    /// The latest request to open an item, until the shell takes it with ``takeOpenRequest()``.
    public private(set) var openRequest: OpenRequest?
    /// The latest request to show the palette, until a browser window takes it with ``takePaletteRequest()``.
    public private(set) var paletteRequest: PaletteMode?
    /// The latest problem to tell the person in a browser window, such as one met in the panel over another app, until a
    /// window takes it with ``takeProblemRequest()``.
    public private(set) var problemRequest: String?
    /// The latest command a window of one item asks a browser window to run, until a window takes it with
    /// ``takeCommandRequest()``.
    public private(set) var commandRequest: BrowserCommand?

    /// The latest notice a window of one item asks a browser window to show, until a window takes it with
    /// ``takeNoticeRequest(now:)``.
    public private(set) var noticeRequest: HandedNotice?

    private struct Stop: Hashable {
        var place: Place
        var itemID: String?
    }

    private var past: [Stop] = []
    private var future: [Stop] = []

    public init(place: Place = .home) {
        self.place = place
    }

    public var canGoBack: Bool { !past.isEmpty }
    public var canGoForward: Bool { !future.isEmpty }

    private var current: Stop { Stop(place: place, itemID: openItemID) }

    /// Moves to `place`, and clears what was forward.
    ///
    /// Going to the place already shown closes an item that is open in it.
    public func go(to place: Place) {
        guard place != self.place || openItemID != nil else { return }
        past.append(current)
        future.removeAll()
        self.place = place
        openItemID = nil
    }

    /// Sets the place a window opens on, as no step of history, so a fresh window has nothing to go back to.
    ///
    /// It acts only on a hub that has not moved.
    public func begin(at place: Place) {
        guard !canGoBack, !canGoForward, openItemID == nil, openRequest == nil else { return }
        self.place = place
    }

    /// Shows `place` in place of the current place, with the same item open, as no new step of history.
    ///
    /// A step back or forward that would show the same again is dropped, so Back and Forward always move.
    public func replace(with place: Place) {
        self.place = place
        if past.last == current { past.removeLast() }
        if future.last == current { future.removeLast() }
    }

    /// Shows `place` with no item open in place of the current step, as no new step of history, as an item that turns
    /// out to be a collection gives way to its collection's page.
    public func showInstead(_ place: Place) {
        self.place = place
        openItemID = nil
        if past.last == current { past.removeLast() }
        if future.last == current { future.removeLast() }
    }

    /// Shows an item in the page of the current place, or the list again with `nil`, as one step of the history.
    public func show(item itemID: String?) {
        guard itemID != openItemID else { return }
        past.append(current)
        future.removeAll()
        openItemID = itemID
    }

    public func back() {
        guard let previous = past.popLast() else { return }
        future.append(current)
        place = previous.place
        openItemID = previous.itemID
    }

    public func forward() {
        guard let next = future.popLast() else { return }
        past.append(current)
        place = next.place
        openItemID = next.itemID
    }

    /// Asks the shell to open an item.
    public func open(_ itemID: String, as opening: ItemOpening? = nil) {
        openRequest = OpenRequest(itemID: itemID, opening: opening)
    }

    /// The pending request, which is then cleared.
    public func takeOpenRequest() -> OpenRequest? {
        defer { openRequest = nil }
        return openRequest
    }

    /// Asks a browser window to show the palette in `mode`, as Search Items does from another app.
    public func askForPalette(_ mode: PaletteMode) {
        paletteRequest = mode
    }

    /// The pending palette request, which is then cleared.
    public func takePaletteRequest() -> PaletteMode? {
        defer { paletteRequest = nil }
        return paletteRequest
    }

    /// Asks a browser window to run `command`, as New Item does from a window that has no page for it.
    public func askToRun(_ command: BrowserCommand) {
        commandRequest = command
    }

    /// The pending command, which is then cleared.
    public func takeCommandRequest() -> BrowserCommand? {
        defer { commandRequest = nil }
        return commandRequest
    }

    /// Asks a browser window to show `notice`, as a window of one item does when it closes after its item went to the
    /// Bin.
    public func askToShow(_ notice: HandedNotice) {
        noticeRequest = notice
    }

    /// The pending notice, which is then cleared, or `nil` when it has waited longer than ``HandedNotice/lifetime``
    /// for a browser window, so one opened later never shows what was done long before.
    public func takeNoticeRequest(now: Date = Date()) -> HandedNotice? {
        defer { noticeRequest = nil }
        guard let notice = noticeRequest, now.timeIntervalSince(notice.madeAt) < HandedNotice.lifetime else {
            return nil
        }
        return notice
    }

    /// Asks a browser window to tell the person of a problem, in words to show.
    public func tell(_ problem: String) {
        problemRequest = problem
    }

    /// The pending problem, which is then cleared.
    public func takeProblemRequest() -> String? {
        defer { problemRequest = nil }
        return problemRequest
    }
}

/// A notice with an Undo that one window asks another to show.
public struct HandedNotice: Hashable, Sendable {
    /// How long, in seconds, a notice stays worth showing.
    public static let lifetime: TimeInterval = 10

    public var text: String
    public var undoAction: ItemAction
    public var ids: [String]
    public var madeAt: Date

    public init(text: String, undoAction: ItemAction, ids: [String], madeAt: Date = Date()) {
        self.text = text
        self.undoAction = undoAction
        self.ids = ids
        self.madeAt = madeAt
    }
}

/// What the palette finds: the Marfa's items, or the app's commands and places.
public enum PaletteMode: Hashable, Sendable {
    case items
    case commands
}

/// What an item's heading shows under its title, which the shell chooses from the item's kind and row.
///
/// The editor draws the title and saves it, but cannot read the item's row, so the shell gives it these with the
/// item's ID and gives them again as the row changes, such as when a save moves the item's edited time.
///
/// They are words and an address, not views: the editor draws the heading in its own page, above the item's text, so
/// that the heading scrolls away with the text, and a web page cannot draw a view.
public struct ItemHeadingLines: Equatable, Sendable {
    /// A bookmark's link under the heading's line.
    public struct Link: Equatable, Sendable {
        /// The address the link opens.
        public var url: URL
        /// The address as the heading shows it, such as `carris.pt/en/tram-28`.
        public var shown: String

        public init(url: URL, shown: String) {
            self.url = url
            self.shown = shown
        }
    }

    /// When the item was edited or saved, such as "Edited today at 09:14", or `nil` for an item with no saved time.
    public var line: String?
    /// A bookmark's link, which shows under the line, or `nil` for none.
    public var link: Link?
    /// Where the title takes the keyboard as the item's page first shows, as a range of its UTF-16 text.
    ///
    /// With `nil`, the keyboard stays where it is. A new item's page gives the caret its own title held when the item
    /// was added.
    public var titleCaret: Range<Int>?

    public init(line: String? = nil, link: Link? = nil, titleCaret: Range<Int>? = nil) {
        self.line = line
        self.link = link
        self.titleCaret = titleCaret
    }
}

/// Builds the views a package supplies to the shell, so the shell depends on none of them.
///
/// The app fills each in when it composes the browser.
public struct PaneProviders {
    /// The editor for the item with this ID, with what its heading shows under the title.
    public var editor: @MainActor (_ itemID: String, _ heading: ItemHeadingLines) -> AnyView
    /// The content of one of Your Marfa's sections.
    public var yourMarfa: @MainActor (_ section: YourMarfaSection) -> AnyView
    /// The sections of Your Marfa that other packages add, which the palette finds by name.
    public var yourMarfaPlaces: [YourMarfaPlace]
    /// The count each section of Your Marfa shows at the end of its row in the list, such as the number of types.
    ///
    /// A section with no count is left out.
    public var yourMarfaCounts: @MainActor () -> [YourMarfaSection: Int]

    public init(
        editor: @escaping @MainActor (_ itemID: String, _ heading: ItemHeadingLines) -> AnyView = { _, _ in
            AnyView(EmptyView())
        },
        yourMarfa: @escaping @MainActor (_ section: YourMarfaSection) -> AnyView = { _ in AnyView(EmptyView()) },
        yourMarfaPlaces: [YourMarfaPlace] = [],
        yourMarfaCounts: @escaping @MainActor () -> [YourMarfaSection: Int] = { [:] }
    ) {
        self.editor = editor
        self.yourMarfa = yourMarfa
        self.yourMarfaPlaces = yourMarfaPlaces
        self.yourMarfaCounts = yourMarfaCounts
    }
}

/// A section of Your Marfa, the name the palette finds it by, and where its list shows it.
///
/// The symbol is an SF Symbols name, or `nil` for the Marfa mark. It is a string because BrowserCore does no drawing; the
/// shell draws it.
public struct YourMarfaPlace: Hashable, Sendable {
    public let section: YourMarfaSection
    public let title: String
    public let group: YourMarfaGroup
    public let symbol: String?

    public init(_ section: YourMarfaSection, title: String, group: YourMarfaGroup, symbol: String?) {
        self.section = section
        self.title = title
        self.group = group
        self.symbol = symbol
    }
}

/// Everything the shell and the packages share, made once by the app for one open Marfa.
///
/// A package never reaches another package's types: the app connects them, through this and what it passes beside it.
@MainActor
public struct BrowserServices {
    public var listings: any ItemListingSource
    public var unsavedText: UnsavedText
    public var navigation: NavigationHub
    public var preferences: AppPreferences
    public var commands: CommandCatalog
    public var panes: PaneProviders
    /// What the status popover reads of the copy's sync and of the changes the Marfa has not taken.
    public var changes: any ChangeReading
    /// The Marfa's address without its scheme, such as `mira.marfa.so`, for the foot of Home, or `nil` where there is none.
    public var instanceHost: String?
    /// The shortcut a command has now, which is the person's own choice where there is one.
    ///
    /// The app fills it from the Shortcuts in Settings, so every place that shows a shortcut reads the same one. It reads
    /// the command's default when nothing is filled in.
    public var shortcut: @MainActor (_ command: BrowserCommand) -> CommandShortcut?

    public init(
        listings: any ItemListingSource, unsavedText: UnsavedText,
        navigation: NavigationHub, preferences: AppPreferences, commands: CommandCatalog, panes: PaneProviders,
        changes: any ChangeReading = NoChanges(), instanceHost: String? = nil,
        shortcut: @escaping @MainActor (_ command: BrowserCommand) -> CommandShortcut? = { $0.defaultShortcut }
    ) {
        self.listings = listings
        self.unsavedText = unsavedText
        self.navigation = navigation
        self.preferences = preferences
        self.commands = commands
        self.panes = panes
        self.changes = changes
        self.instanceHost = instanceHost
        self.shortcut = shortcut
    }
}
