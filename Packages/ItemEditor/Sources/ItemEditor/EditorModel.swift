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
    /// The item's pictures, or `nil` when its document takes none.
    private let pictures: (any PictureAttaching)?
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
        let pictures = document as? any PictureAttaching
        self.pictures = pictures
        session = EditorSession(document: document, unsavedText: unsavedText, rescue: rescue)
        controller = EditorPageController(
            folder: folder, itemID: document.id, picture: { await pictures?.picture(at: $0) })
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
        handlers.filesLeftOut = { session.pageTrouble($0.words) }
        handlers.picturesNotPlaced = { [weak self] in self?.tellNotPlaced($0) }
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
        handlers.request = { [weak self] request in
            switch request {
            case .suggest(let query, let item):
                return await links.titles(matching: query, in: item)
            case .resolve(let item, let pageLinks):
                let answers = await Self.answers(for: pageLinks, in: session.body, item: item, links: links)
                return ["links": answers.map { ["missing": $0 == .missing] }]
            case .importPicture(_, let data, let mimeType, let name, let earlier):
                return await self?.importPicture(data, mimeType: mimeType, name: name, earlier: earlier)
                    ?? ["refused": true]
            case .exportPicture(_, let reference):
                guard let picture = await self?.pictures?.picture(at: reference) else { return nil }
                return ["data": picture.data.base64EncodedString(), "mimeType": picture.mimeType]
            }
        }
        controller.handlers = handlers
        controller.webView.takesPictures = { [weak self] in self?.takesPictures ?? false }
        controller.webView.dropPictures = { [weak self] files, point in
            guard let self else { return }
            Task { await self.dropPictures(files, at: point) }
        }
    }

    // MARK: Pictures

    /// Whether a drop of files on the text goes to the editor now: it then puts pictures in, or says why it can't.
    private var takesPictures: Bool { pictures != nil && !leaving && controller.takesPictures }

    /// Adds a pasted picture to the item's attachments, and answers the page with the reference to write into the text,
    /// or with a refusal the person has been told of, which ends the paste with nothing more inserted.
    ///
    /// - Parameter earlier: The pictures the same paste attached before this one, which a refusal leaves out of the
    ///   text, so the person is told of them with the Markdown that shows them.
    func importPicture(_ data: Data, mimeType: String, name: String, earlier: [PlacedPicture]) async -> [String: Any] {
        let refused: [String: Any] = ["refused": true]
        // The page is locked, and its text saved, once the editor leaves: what it inserts then is not kept.
        guard !leaving else {
            tellNotPlaced(earlier)
            return refused
        }
        let reason =
            pictures == nil
            ? EditorPictures.notTaken
            : EditorPictures.refusal(for: session)
                ?? (mimeType.lowercased().hasPrefix("image/") ? nil : EditorPictures.notAPicture)
        if let reason {
            session.pageTrouble(reason)
            tellNotPlaced(earlier)
            return refused
        }
        let fileName = EditorPictures.fileName(name, mimeType: mimeType)
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: fileName)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file)
        } catch {
            session.pageTrouble(error.localizedDescription)
            tellNotPlaced(earlier)
            return refused
        }
        guard let picture = await attach(file, mimeType: mimeType) else {
            tellNotPlaced(earlier)
            return refused
        }
        let placed = PlacedPicture(reference: picture.reference, alt: fileName)
        guard !leaving else {
            tellNotPlaced(earlier + [placed])
            return refused
        }
        return ["reference": placed.reference]
    }

    /// Adds dropped pictures to the item's attachments and puts them in the text at `point`, or says why it can't.
    ///
    /// A drop with a file that is not a picture attaches nothing.
    func dropPictures(_ files: [URL], at point: CGPoint) async {
        let pictures = files.compactMap { file in EditorPictures.mimeType(of: file).map { (file, $0) } }
        guard pictures.count == files.count else { return session.pageTrouble(EditorPictures.notAPicture) }
        let reason = self.pictures == nil ? EditorPictures.notTaken : EditorPictures.refusal(for: session)
        if let reason { return session.pageTrouble(reason) }
        var placed: [PlacedPicture] = []
        for (file, mimeType) in pictures where !leaving {
            if let picture = await attach(file, mimeType: mimeType) {
                placed.append(PlacedPicture(reference: picture.reference, alt: file.lastPathComponent))
            }
        }
        guard !placed.isEmpty else { return }
        if leaving {
            tellNotPlaced(placed)
        } else if !(await controller.insertPictures(placed, at: point)) {
            tellNotPlaced(placed)
        }
    }

    /// Attaches the picture in `file` to the item, or tells the person why it could not.
    private func attach(_ file: URL, mimeType: String) async -> AttachedPicture? {
        guard let pictures else {
            session.pageTrouble(EditorPictures.notTaken)
            return nil
        }
        do {
            return try await pictures.attachPicture(file, mimeType: mimeType)
        } catch let refusal as PictureRefusal {
            session.pageTrouble(refusal.reason)
        } catch {
            session.pageTrouble(error.localizedDescription)
        }
        return nil
    }

    /// Tells the person of pictures that are in the item's attachments but not its text, with the Markdown that shows
    /// them, to paste.
    private func tellNotPlaced(_ placed: [PlacedPicture]) {
        guard !placed.isEmpty else { return }
        let reason = leaving ? EditorPictures.closedFirst(placed.count) : EditorPictures.notPlaced(placed.count)
        guard let reports else { return session.pageTrouble(reason) }
        let item = session.title.isEmpty ? String(localized: "Untitled", bundle: .module) : session.title
        reports.tell(
            UnkeptTextReport(
                item: item, failures: [.init(name: EditorPart.body.fieldName, reason: reason)], files: [],
                text: EditorPictures.markdown(of: placed)))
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
