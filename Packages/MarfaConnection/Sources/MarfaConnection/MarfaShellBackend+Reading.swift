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
    /// A page of the rows of the item `id`'s table `table`.
    func rows(of id: String, in table: String, _ query: RowsQuery) async throws -> TableRowPage
    /// The name each item of `ids` the copy holds is shown by.
    func names(of ids: [String]) async throws -> [String: String]
    func thumbnail(of id: String) async throws -> Thumbnail?
    func originalItem(id: String) async throws -> Item?
    /// The first item `filters` select, which names a limit of one.
    func firstItem(_ filters: ListFilters) async throws -> Item?
    /// The first `limit` edges from `id` of one `type`, with how many the copy holds.
    func edges(from id: String, type: String, limit: Int) async throws -> EdgePage
    /// The first `limit` edges to `id` of one `type`, with how many the copy holds.
    func edges(to id: String, type: String, limit: Int) async throws -> EdgePage
    /// How many active items `counted` finds for `id`.
    func count(of id: String, _ counted: Counted) async throws -> Int?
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

    func edges(from id: String, type: String, limit: Int) async throws -> EdgePage {
        try await copy.edges.from(id, types: [type], limit: limit)
    }

    func edges(to id: String, type: String, limit: Int) async throws -> EdgePage {
        try await copy.edges.to(id, types: [type], limit: limit)
    }

    func count(of id: String, _ counted: Counted) async throws -> Int? {
        try await copy.counts(of: [id], counted).first?.total
    }

    func rows(of id: String, in table: String, _ query: RowsQuery) async throws -> TableRowPage {
        try await copy.tables.rows(of: id, in: table, query).value
    }

    func names(of ids: [String]) async throws -> [String: String] {
        let found = try await copy.items.get(ids).rows
        let displays = try await copy.items.displays(of: found)
        var names: [String: String] = [:]
        for (item, display) in zip(found, displays) { names[item.id] = display.name }
        return names
    }
}

extension MarfaShellBackend {
    /// The most items one group of links names in the panel.
    static let mostLinked = 5
    /// How many IDs one read of the linked items takes.
    static let linkChunk = 10
    /// The most chunks of linked items read for one kind of link.
    ///
    /// The edges of one kind are read only as far as those chunks reach (`mostEdgesRead`), so a hub item with
    /// thousands of links costs a bounded number of reads.
    static let mostLinkChunks = 5
    /// The most edges read for one kind of link: the IDs the chunks can reach.
    static let mostEdgesRead = linkChunk * mostLinkChunks
    /// The table of a conversation's messages.
    static let messagesTable = "messages"
    /// The most columns one read of a table's rows asks for, which the copy allows.
    static let mostTableColumns = 64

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
        // A copy that downloads everything again answers for its items and refuses its links.
        let groups: [LinkGroup]?
        do {
            groups = try await linkGroups(of: itemID)
        } catch let error as MarfaError where error.isHydrationNeeded {
            groups = nil
        }
        let headings = await Self.headings(of: item.body)
        // A mark that cannot be read is lost alone, as the links in the text are.
        let mark = try? await conflictedOriginal(of: item)
        return ItemDetail(
            tags: item.tags, properties: properties, links: groups ?? [], headings: headings, version: item.version,
            conflictedCopyOf: mark, linksAreUnread: groups == nil)
    }

    /// Where the original of `item` stands, or `nil` when `item` is not a conflicted copy.
    ///
    /// The copy's tag and its one `derived-from` edge say so in every state of the copy, the Bin included. The
    /// original is read from the Bin too, for its own standing.
    private func conflictedOriginal(of item: Item) async throws -> ConflictedCopyOriginal? {
        guard item.tags.contains(Self.conflictedCopyTag) else { return nil }
        let derived = try await reads.edges(from: item.id, type: Edge.derivedFrom, limit: 1)
        guard let originalID = derived.edges.first?.toId,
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
        // The first signal comes at once, and a copy that downloads sends one as its links can be read again.
        for await _ in edgeChanges() {
            do {
                return try await heldTranscript(of: recordingID)
            } catch let error as MarfaError where error.isHydrationNeeded {}
        }
        throw CancellationError()
    }

    private func heldTranscript(of recordingID: String) async throws -> String? {
        let candidates = try await copy.edges.to(recordingID, types: [Edge.derivedFrom]).edges.map(\.fromId)
        guard !candidates.isEmpty else { return nil }
        let items = try await copy.items.get(candidates).rows
        return items.first { item in
            item.properties["mime_type"]?.string?.hasPrefix(Self.transcriptType) == true
        }?.id
    }

    public func messages(of conversationID: String, after cursor: String?, limit: Int) async throws -> MessagePage {
        let page = try await reads.rows(
            of: conversationID, in: Self.messagesTable, RowsQuery(limit: limit, cursor: cursor))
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

    public func tableRows(of tableID: String, after cursor: String?, limit: Int) async throws -> TablePage {
        guard let item = try await copy.items.get([tableID], includingBin: true).rows.first else {
            throw DataError.notHereYet
        }
        guard let declared = item.properties["columns"]?.object?.members, !declared.isEmpty else {
            return TablePage(columns: [], rows: [])
        }
        let columns = Array(declared.prefix(Self.mostTableColumns))
        let page = try await reads.rows(
            of: tableID, in: RowDetails.tableName, RowsQuery(limit: limit, cursor: cursor, columns: columns.map(\.key)))
        let linked = columns.filter { $0.value.object?["type"]?.string == "item" }.map(\.key)
        let ids = Self.unique(page.rows.flatMap { row in linked.compactMap { row.values[$0]?.string } }, without: nil)
        let titles = ids.isEmpty ? [:] : try await reads.names(of: ids)
        let table = RowDetails.table(columns: columns, rows: page.rows, titles: titles)
        return TablePage(
            columns: table.columns,
            rows: zip(page.rows, table.rows).map { TablePage.Row(id: $0.id, cells: $1) },
            next: page.nextCursor)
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

    private static let counted: [LinkKind: Counted] = {
        var counted: [LinkKind: Counted] = [:]
        for (type, kind) in outgoingKinds { counted[kind] = .backref(edgeType: type) }
        for (type, kind) in incomingKinds { counted[kind] = .edge(edgeType: type) }
        return counted
    }()

    /// The IDs in their first order, each once, and not `own`.
    private static func unique(_ ids: [String], without own: String?) -> [String] {
        var seen: Set<String> = own.map { [$0] } ?? []
        return ids.filter { seen.insert($0).inserted }
    }

    /// The groups to show of the links of `itemID`, read from its edges and its text.
    private func linkGroups(of itemID: String) async throws -> [LinkGroup] {
        var targets: [LinkKind: [String]] = [:]
        var clipped: Set<LinkKind> = []
        for (type, kind) in Self.outgoingKinds {
            let page = try await reads.edges(from: itemID, type: type, limit: Self.mostEdgesRead)
            targets[kind] = page.edges.map(\.toId)
            if page.nextCursor != nil { clipped.insert(kind) }
        }
        for (type, kind) in Self.incomingKinds {
            let page = try await reads.edges(to: itemID, type: type, limit: Self.mostEdgesRead)
            targets[kind] = page.edges.map(\.fromId)
            if page.nextCursor != nil { clipped.insert(kind) }
        }
        // A link that cannot be read, or that names an item the copy does not hold, is simply not shown.
        let bodyLinks = (try? await reads.bodyLinks(of: itemID)) ?? BodyLinks()
        for link in bodyLinks.links {
            if case .item(let id) = link.target { targets[.references, default: []].append(id) }
        }
        return try await linkGroups(
            of: itemID, targets.mapValues { Self.unique($0, without: itemID) }, clipped: clipped)
    }

    /// The groups to show: for each kind, the first items the copy holds, reading the IDs in chunks until the panel's
    /// five are found, the IDs run out or the chunk cap is reached, so an ID the copy does not hold never takes a place.
    ///
    /// `more` counts only items found to resolve. Where IDs were left unread, or `clipped` says the kind has edges
    /// beyond those read, the group takes the count read, as `RowDetails.read` counts; where that cannot be answered,
    /// the group says its count is not exact.
    private func linkGroups(
        of itemID: String, _ targets: [LinkKind: [String]], clipped: Set<LinkKind>
    ) async throws -> [LinkGroup] {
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
            var moreIsCounted = next >= ids.count && !clipped.contains(kind)
            if !moreIsCounted, let total = await count(of: itemID, kind) {
                (more, moreIsCounted) = (max(0, total - shown.count), true)
            }
            groups.append(LinkGroup(kind: kind, items: shown, more: more, moreIsCounted: moreIsCounted))
        }
        return groups
    }

    /// How many active items an item has of one kind of link, or `nil` where the count cannot be read.
    ///
    /// An outgoing edge counts as `backref` and an incoming one as `edge`, as `RowDetails.read` counts children and a
    /// collection's members.
    private func count(of itemID: String, _ kind: LinkKind) async -> Int? {
        guard let counted = Self.counted[kind] else { return nil }
        return try? await reads.count(of: itemID, counted)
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
