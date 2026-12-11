import BrowserCore
import Foundation
import Marfa

/// The reads of a working copy that the package's fake copy cannot make: the links in an item's text, the rows of an
/// item's table and an item's thumbnail.
///
/// The adapter reaches them through this protocol so that a test scripts them.
@MainActor
protocol CopyReads {
    func bodyLinks(of id: String) async throws -> BodyLinks
    func messageRows(of id: String, after cursor: String?, limit: Int) async throws -> TableRowPage
    func thumbnail(of id: String) async throws -> Thumbnail?
    func originalItem(id: String) async throws -> Item?
    /// The first item `filters` select, which names a limit of one.
    func firstItem(_ filters: ListFilters) async throws -> Item?
}

/// The reads of a working copy.
struct CopyReadCalls: CopyReads {
    let copy: WorkingCopy

    func bodyLinks(of id: String) async throws -> BodyLinks {
        try await copy.items.links(in: id)
    }

    func thumbnail(of id: String) async throws -> Thumbnail? {
        try await copy.items.thumbnail(id)
    }

    func originalItem(id: String) async throws -> Item? {
        try await copy.items.get([id], includingBin: true).rows.first
    }

    func firstItem(_ filters: ListFilters) async throws -> Item? {
        try await copy.items.list(filters).rows.first
    }

    func messageRows(of id: String, after cursor: String?, limit: Int) async throws -> TableRowPage {
        try await copy.tables.rows(of: id, in: MarfaShellBackend.messagesTable, RowsQuery(limit: limit, cursor: cursor))
            .value
    }
}

extension MarfaShellBackend {
    /// The most items one group of links names in the panel.
    static let mostLinked = 5
    /// How many IDs one read of the linked items takes.
    static let linkChunk = 10
    /// The most chunks of linked items read for one kind of link.
    ///
    /// The item's edges are all read first, however many there are.
    static let mostLinkChunks = 5
    /// The table of a conversation's messages.
    static let messagesTable = "messages"

    private static let conflictedCopyTag = "conflicted-copy"
    private static let transcriptType = "text/vtt"

    // MARK: ItemReading

    public func detail(of itemID: String, properties names: [String]) async throws -> ItemDetail? {
        guard let item = try await copy.items.get([itemID], includingBin: true).rows.first else { return nil }
        var properties = JSONObject()
        if names.contains(ItemDetail.everyProperty) {
            properties = item.properties
        } else {
            for name in names {
                if let value = item.properties[name] { properties[name] = value }
            }
        }
        let outgoing = try await copy.edges.from(itemID)
        let incoming = try await copy.edges.to(itemID)
        var targets: [LinkKind: [String]] = [:]
        for edge in outgoing {
            if let kind = Self.outgoingKinds[edge.edgeType] { targets[kind, default: []].append(edge.toId) }
        }
        for edge in incoming {
            if let kind = Self.incomingKinds[edge.edgeType] { targets[kind, default: []].append(edge.fromId) }
        }
        // A link that cannot be read, or that names an item the copy does not hold, is simply not shown.
        let bodyLinks = (try? await reads.bodyLinks(of: itemID)) ?? BodyLinks()
        for link in bodyLinks.links {
            if case .item(let id) = link.target { targets[.references, default: []].append(id) }
        }
        let groups = try await linkGroups(of: itemID, targets.mapValues { Self.unique($0, without: itemID) })
        let headings = await Self.headings(of: item.body)
        // A mark that cannot be read is lost alone, as the links in the text are.
        let mark = try? await conflictedOriginal(of: item, outgoing: outgoing)
        return ItemDetail(
            tags: item.tags, properties: properties, links: groups, headings: headings, version: item.version,
            conflictedCopyOf: mark)
    }

    /// Where the original of `item` stands, or `nil` when `item` is not a conflicted copy.
    ///
    /// The copy's tag and its one `derived-from` edge say so in every state of the copy, the Bin included. The
    /// original is read from the Bin too, for its own standing.
    private func conflictedOriginal(of item: Item, outgoing: [Edge]) async throws -> ConflictedCopyOriginal? {
        guard item.tags.contains(Self.conflictedCopyTag) else { return nil }
        guard let originalID = outgoing.first(where: { $0.edgeType == Edge.derivedFrom })?.toId,
            let original = try await reads.originalItem(id: originalID)
        else { return .notOnThisMac }
        if original.state == .trashed { return .inBin }
        return .here(RelatedItem(id: original.id, title: original.title, type: original.type))
    }

    public func tags(of itemIDs: [String]) async throws -> [String: [String]] {
        guard !itemIDs.isEmpty else { return [:] }
        let items = try await copy.items.get(itemIDs).rows
        return Dictionary(items.map { ($0.id, $0.tags) }, uniquingKeysWith: { first, _ in first })
    }

    public func transcriptItem(of recordingID: String) async throws -> String? {
        let candidates = try await copy.edges.to(recordingID).filter { $0.edgeType == Edge.derivedFrom }.map(\.fromId)
        guard !candidates.isEmpty else { return nil }
        let items = try await copy.items.get(candidates).rows
        return items.first { item in
            item.properties["mime_type"]?.string?.hasPrefix(Self.transcriptType) == true
        }?.id
    }

    public func messages(of conversationID: String, after cursor: String?, limit: Int) async throws -> MessagePage {
        let page = try await reads.messageRows(of: conversationID, after: cursor, limit: limit)
        let attachments = page.rows.compactMap { $0.values["attachment"]?.string }
        let known = try await linkedItems(Self.unique(attachments, without: nil))
        let messages = page.rows.map { row in
            ConversationMessage(
                id: row.id, author: row.values["author"]?.string ?? "", text: row.values["text"]?.string,
                sentAt: row.values["sent_at"]?.string.flatMap { ItemDate.parse($0)?.date },
                attachment: row.values["attachment"]?.string.flatMap { known[$0] })
        }
        return MessagePage(messages: messages, next: page.nextCursor)
    }

    // MARK: Helpers

    /// The headings of an item's text, read off the main actor: a text can be megabytes long.
    @concurrent static func headings(of body: String?) async -> [MarkdownHeading] {
        body.map(MarkdownHeadings.of) ?? []
    }

    private static let outgoingKinds: [String: LinkKind] = [
        Edge.parentOf: .children, Edge.inCollection: .inCollection, Edge.inFolder: .inFolder,
        Edge.inThread: .inThread, Edge.attachedTo: .attachedTo, Edge.references: .references, Edge.about: .about,
    ]

    private static let incomingKinds: [String: LinkKind] = [
        Edge.parentOf: .parent, Edge.inCollection: .contents, Edge.attachedTo: .attachments,
        Edge.references: .referencedBy, Edge.about: .subjectOf, Edge.excerptOf: .excerpts,
    ]

    /// The IDs in their first order, each once, and not `own`.
    private static func unique(_ ids: [String], without own: String?) -> [String] {
        var seen: Set<String> = own.map { [$0] } ?? []
        return ids.filter { seen.insert($0).inserted }
    }

    /// The groups to show: for each kind, the first items the copy holds, reading the IDs in chunks until the panel's
    /// five are found, the IDs run out or the chunk cap is reached, so an ID the copy does not hold never takes a place.
    ///
    /// `more` counts only items found to resolve. Where IDs were left unread, a collection's contents take the count
    /// read, and any other group says its count is not exact.
    private func linkGroups(of itemID: String, _ targets: [LinkKind: [String]]) async throws -> [LinkGroup] {
        var groups: [LinkGroup] = []
        for kind in LinkKind.allCases {
            let ids = targets[kind] ?? []
            var items: [RelatedItem] = []
            var next = 0
            var chunks = 0
            while items.count < Self.mostLinked, next < ids.count, chunks < Self.mostLinkChunks {
                let chunk = Array(ids[next..<min(next + Self.linkChunk, ids.count)])
                next += chunk.count
                chunks += 1
                let known = try await linkedItems(chunk)
                items += chunk.compactMap { known[$0] }
            }
            guard !items.isEmpty else { continue }
            // The chunk that found the fifth may hold more than the fifth: those belong to "more" too.
            let shown = Array(items.prefix(Self.mostLinked))
            var more = items.count - shown.count
            var moreIsCounted = next >= ids.count
            if kind == .contents, !moreIsCounted, let total = await memberCount(of: itemID) {
                (more, moreIsCounted) = (max(0, total - shown.count), true)
            }
            groups.append(LinkGroup(kind: kind, items: shown, more: more, moreIsCounted: moreIsCounted))
        }
        return groups
    }

    /// How many active items a collection holds, or `nil` where the count cannot be read.
    private func memberCount(of collectionID: String) async -> Int? {
        let counts = try? await copy.counts(of: [collectionID], .edge(edgeType: Edge.inCollection))
        return counts?.first?.total
    }

    private func linkedItems(_ ids: [String]) async throws -> [String: RelatedItem] {
        guard !ids.isEmpty else { return [:] }
        let items = try await copy.items.get(ids).rows
        return Dictionary(
            items.map { ($0.id, RelatedItem(id: $0.id, title: $0.title, type: $0.type)) },
            uniquingKeysWith: { first, _ in first })
    }
}

extension Edge {
    fileprivate static let parentOf = "parent-of"
    fileprivate static let inCollection = "in-collection"
    fileprivate static let inFolder = "in-folder"
    fileprivate static let inThread = "in-thread"
    fileprivate static let attachedTo = "attached-to"
    fileprivate static let references = "references"
    fileprivate static let about = "about"
    fileprivate static let excerptOf = "excerpt-of"
    fileprivate static let derivedFrom = "derived-from"
}
