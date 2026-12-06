import BrowserCore
import Foundation
import Observation

/// One open item: its session, its page and the links between them and the rest of the app.
@MainActor
@Observable
final class EditorModel {
    let session: EditorSession
    let controller: EditorPageController
    /// Items a link in the text could name, for the person to choose from.
    var linkChoices: [LinkedItem] = []
    /// A quiet note about a link that was followed.
    var linkNote: String?

    private let links: any ItemLinkSource
    private let navigation: NavigationHub

    init(
        folder: URL, document: any ItemDocument, unsavedText: UnsavedText, links: any ItemLinkSource,
        navigation: NavigationHub, rescue: TextRescue, presence: AsyncStream<ItemPresence>?
    ) {
        self.links = links
        self.navigation = navigation
        session = EditorSession(document: document, unsavedText: unsavedText, rescue: rescue, presence: presence)
        controller = EditorPageController(folder: folder, itemID: document.id)
        wire()
    }

    private func wire() {
        let session = session
        let links = links
        var handlers = EditorPageHandlers()
        handlers.changed = { markdown, replaced in session.bodyEdited(markdown, replaced: replaced) }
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
            Task { await self?.follow(AuthoredLink(page: link, in: session.body), in: item) }
        }
        handlers.request = { request in
            switch request {
            case .suggest(let query, let item):
                return await links.titles(matching: query, in: item)
            case .resolve(let item, let pageLinks):
                var answers: [[String: Any]] = []
                for link in pageLinks {
                    let answer = await links.answer(for: AuthoredLink(page: link, in: session.body), in: item)
                    answers.append(["missing": answer == .missing])
                }
                return ["links": answers]
            }
        }
        controller.handlers = handlers
    }

    func start() async {
        session.attach(controller)
        await session.start()
    }

    /// Saves what is unsaved and lets the page go.
    func stop() async {
        // An unstructured task, so the save runs to its end even when the view that asked has been cancelled.
        let session = session
        await Task { await session.stop() }.value
        session.detach(controller)
        controller.teardown()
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
    /// A link the page posted, with the text of `body` it stands in: its table when it is in a table cell, else its line.
    init(page link: PageLink, in body: String) {
        let lines = body.split(separator: "\n", omittingEmptySubsequences: false)
        func isRow(_ line: Substring) -> Bool { line.drop { $0 == " " }.hasPrefix("|") }
        let candidates = lines.indices.filter { lines[$0].contains(link.raw) }
        guard let at = candidates.first(where: { isRow(lines[$0]) }) ?? candidates.first else {
            self.init(raw: link.raw, target: link.target)
            return
        }
        var first = at
        var last = at
        if isRow(lines[at]) {
            while first > lines.startIndex, isRow(lines[first - 1]) { first -= 1 }
            while last < lines.index(before: lines.endIndex), isRow(lines[last + 1]) { last += 1 }
        }
        self.init(raw: link.raw, target: link.target, context: lines[first...last].joined(separator: "\n"))
    }
}
