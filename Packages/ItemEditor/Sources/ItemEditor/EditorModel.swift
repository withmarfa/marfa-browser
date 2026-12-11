import BrowserCore
import Foundation
import Observation

/// One open item: its session, its page and the links between them and the rest of the app.
@MainActor
@Observable
final class EditorModel {
    let session: EditorSession
    let controller: EditorPageController
    let find: EditorFind
    /// Items a link in the text could name, for the person to choose from.
    var linkChoices: [LinkedItem] = []
    /// A quiet note about a link that was followed.
    var linkNote: String?
    /// Whether the editor is saving its text before it goes, and takes no more typing.
    private(set) var leaving = false

    private let links: any ItemLinkSource
    private let navigation: NavigationHub
    private let reports: UnkeptTextReports?
    @ObservationIgnored private var stopping: Task<Void, Never>?
    @ObservationIgnored private var closing: Task<Void, Never>?
    @ObservationIgnored private var settingsWatch: Task<Void, Never>?

    /// - Parameter preferences: The Editor settings, which the text follows while the editor is open.
    init(
        folder: URL, document: any ItemDocument, unsavedText: UnsavedText, links: any ItemLinkSource,
        navigation: NavigationHub, rescue: TextRescue, preferences: AppPreferences,
        reports: UnkeptTextReports? = nil
    ) {
        self.links = links
        self.navigation = navigation
        self.reports = reports
        session = EditorSession(document: document, unsavedText: unsavedText, rescue: rescue)
        controller = EditorPageController(folder: folder, itemID: document.id)
        find = EditorFind(controller: controller)
        wire()
        follow(preferences)
    }

    /// Keeps the page drawn and typing as the Editor settings say, from the first time the page loads.
    private func follow(_ preferences: AppPreferences) {
        let controller = controller
        controller.apply(EditorTextSettings(preferences))
        settingsWatch = Task { [weak controller] in
            for await settings in Observations({ EditorTextSettings(preferences) }) {
                controller?.apply(settings)
            }
        }
    }

    private func wire() {
        let session = session
        let links = links
        var handlers = EditorPageHandlers()
        handlers.changed = { markdown, generation in session.bodyEdited(markdown, generation: generation) }
        handlers.titleChanged = { title in session.titleEdited(title) }
        handlers.hiddenText = { text in session.keepRefusedText(text) }
        handlers.failed = { _ in
            session.pageTrouble(
                String(localized: "The editor couldn’t make that change, so your text is as it was.", bundle: .module))
        }
        handlers.pageLost = {
            session.pageTrouble(
                String(
                    localized:
                        "The editor stopped unexpectedly, so the last thing you typed in this item might not be saved. Check the item when it shows again.",
                    bundle: .module))
        }
        handlers.openItemLink = { [weak self] item, link in
            let body = session.body
            Task {
                let authored =
                    await AuthoredLink.placing([link], in: body).first
                    ?? AuthoredLink(raw: link.raw, target: link.target)
                await self?.follow(authored, in: item)
            }
        }
        handlers.request = { request in
            switch request {
            case .suggest(let query, let item):
                return await links.titles(matching: query, in: item)
            case .resolve(let item, let pageLinks):
                let answers = await Self.answers(for: pageLinks, in: session.body, item: item, links: links)
                return ["links": answers.map { ["missing": $0 == .missing] }]
            }
        }
        controller.handlers = handlers
    }

    func start() async {
        session.attach(controller)
        await session.start()
    }

    /// Locks the editor, saves what is unsaved and lets the page go.
    ///
    /// The editor stays on screen while it saves, so it takes no typing from the start: the session saves only what was
    /// typed before. A second call waits for the first.
    func stop() async {
        if stopping == nil {
            leaving = true
            settingsWatch?.cancel()
            controller.lock()
            let session = session
            let controller = controller
            // An unstructured task, so the save runs to its end even when the view that asked has been cancelled.
            stopping = Task {
                await session.stop()
                session.detach(controller)
                controller.teardown()
            }
        }
        await stopping?.value
    }

    /// Stops the editor as its pane goes, such as when its window closes, and tells the person at once, in `reports`, of
    /// text that could not be saved.
    ///
    /// A window close never waits: the save goes on after the window has gone, as it does when leaving an item. The
    /// notices that would name a file close with the pane, so the report does. With no `reports`, the text stays
    /// registered until a quit or a sign-out reports it. A second call waits for the first.
    func close() async {
        if closing == nil {
            let session = session
            let reports = reports
            closing = Task {
                await self.stop()
                guard let reports, let report = await session.reportAfterClosing() else { return }
                reports.tell(report)
            }
        }
        await closing?.value
    }

    /// What each of the page's `pageLinks` names, where it stands in `body`.
    ///
    /// It runs away from the main actor, since reading a long body takes long enough to stall the window.
    @concurrent
    nonisolated static func answers(
        for pageLinks: [PageLink], in body: String, item: String, links: any ItemLinkSource
    ) async -> [LinkAnswer] {
        await links.answers(for: AuthoredLink.contexts(of: pageLinks, in: body), in: item)
    }

    /// Follows a link in the text to the item it names.
    func follow(_ link: AuthoredLink, in item: String) async {
        linkNote = nil
        switch await links.answer(for: link, in: item) {
        case .item(let target):
            navigation.open(target.id)
        case .choices(let items):
            if items.count > 1 { linkChoices = items }
        case .missing:
            linkNote = String(localized: "No item is called “\(link.target)”.", bundle: .module)
        }
    }

    func open(_ item: LinkedItem) {
        linkChoices = []
        navigation.open(item.id)
    }
}

extension AuthoredLink {
    /// The links the page posted, each with the text of `body` it stands in.
    ///
    /// That is its table when it is in a table cell, else its line. A link the body does not hold stands in its own
    /// text.
    ///
    /// The body is read once for every link, however many there are.
    static func contexts(of links: [PageLink], in body: String) -> [AuthoredLink] {
        let wanted = Set(links.map(\.raw))
        let lines = body.split(separator: "\n", omittingEmptySubsequences: false)
        func isRow(_ line: Substring) -> Bool { line.drop { $0 == " " }.hasPrefix("|") }
        var firstLine: [String: Int] = [:]
        var firstRow: [String: Int] = [:]
        // The first row of the table that holds each row asked about.
        var tableStart: [Int: Int] = [:]
        var start: Int?
        for (index, line) in lines.enumerated() {
            let row = isRow(line)
            start = row ? (start ?? index) : nil
            guard line.contains("[[") else { continue }
            for raw in spans(in: line) where wanted.contains(raw) {
                if firstLine[raw] == nil { firstLine[raw] = index }
                if row, firstRow[raw] == nil, let start {
                    firstRow[raw] = index
                    tableStart[index] = start
                }
            }
        }
        var tables: [Int: String] = [:]
        return links.map { link in
            if let row = firstRow[link.raw], let first = tableStart[row] {
                if let table = tables[first] { return AuthoredLink(raw: link.raw, target: link.target, context: table) }
                var last = row
                while last + 1 < lines.count, isRow(lines[last + 1]) { last += 1 }
                let table = lines[first...last].joined(separator: "\n")
                tables[first] = table
                return AuthoredLink(raw: link.raw, target: link.target, context: table)
            }
            if let line = firstLine[link.raw] {
                return AuthoredLink(raw: link.raw, target: link.target, context: String(lines[line]))
            }
            return AuthoredLink(raw: link.raw, target: link.target)
        }
    }

    /// ``contexts(of:in:)`` away from the caller's actor, since reading a long body takes long enough to stall the
    /// window.
    @concurrent
    static func placing(_ links: [PageLink], in body: String) async -> [AuthoredLink] {
        contexts(of: links, in: body)
    }

    /// The text from each `[[` in `line` to the next `]]`.
    private static func spans(in line: Substring) -> [String] {
        var result: [String] = []
        var rest = line[...]
        while let open = rest.firstRange(of: "[["), let close = rest[open.upperBound...].firstRange(of: "]]") {
            result.append(String(rest[open.lowerBound..<close.upperBound]))
            rest = rest[rest.index(after: open.lowerBound)...]
        }
        return result
    }
}
