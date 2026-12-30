import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import TestSupport
import Testing

@testable import MarfaConnection

/// The reads the fake copy cannot make, scripted.
@MainActor
final class ScriptedReads: CopyReads {
    var links: [String: BodyLinks] = [:]
    var linksFail = false
    var thumbnails: [String: Thumbnail] = [:]
    var originalFails = false
    /// The working copy the original is read from, set by the rig.
    var copy: WorkingCopy?
    var rows: [String: [TableRowPage]] = [:]
    private(set) var rowsAsked: [String?] = []
    /// The table and the columns each read of rows asked for.
    private(set) var tablesAsked: [String] = []
    private(set) var columnsAsked: [[String]?] = []
    /// What the first-item read answers, and the filters each read asked with.
    var firstItems: [Item] = []
    private(set) var listed: [ListFilters] = []
    /// Each edge read made, and how many edges it returned.
    private(set) var edgeReads: [EdgeRead] = []
    /// What each count read answers, by item and what is counted; a read with no answer cannot be answered.
    var totals: [CountKey: Int] = [:]

    struct CountKey: Hashable {
        var id: String
        var counted: Counted
    }

    struct EdgeRead: Equatable {
        var type: String
        var limit: Int
        var returned: Int
    }

    func bodyLinks(of id: String) async throws -> BodyLinks {
        if linksFail { throw MarfaError.noConnection(message: "The copy cannot answer.") }
        return links[id] ?? BodyLinks()
    }

    func thumbnail(of id: String) async throws -> Thumbnail? { thumbnails[id] }

    func originalItem(id: String) async throws -> Item? {
        if originalFails { throw MarfaError.noConnection(message: "The copy cannot answer.") }
        return try await copy?.items.get([id], includingBin: true).rows.first
    }

    func firstItem(_ filters: ListFilters) async throws -> Item? {
        listed.append(filters)
        return firstItems.first
    }

    func edges(from id: String, type: String, limit: Int) async throws -> EdgePage {
        let page = try await #require(copy).edges.from(id, types: [type], limit: limit)
        edgeReads.append(EdgeRead(type: type, limit: limit, returned: page.edges.count))
        return page
    }

    func edges(to id: String, type: String, limit: Int) async throws -> EdgePage {
        let page = try await #require(copy).edges.to(id, types: [type], limit: limit)
        edgeReads.append(EdgeRead(type: type, limit: limit, returned: page.edges.count))
        return page
    }

    func count(of id: String, _ counted: Counted) async throws -> Int? {
        guard let total = totals[CountKey(id: id, counted: counted)] else {
            throw MarfaError.noConnection(message: "The copy cannot answer.")
        }
        return total
    }

    func names(of ids: [String]) async throws -> [String: String] {
        let found = try await #require(copy).items.get(ids).rows
        return Dictionary(uniqueKeysWithValues: found.map { ($0.id, $0.title ?? "") })
    }

    func rows(of id: String, in table: String, _ query: RowsQuery) async throws -> TableRowPage {
        rowsAsked.append(query.cursor)
        tablesAsked.append(table)
        columnsAsked.append(query.columns)
        let pages = rows[id] ?? []
        let index = query.cursor.flatMap(Int.init) ?? 0
        return pages.indices.contains(index) ? pages[index] : TableRowPage()
    }
}

enum ReadFixtures {
    /// An edge ID that sorts in the order of `position`, which is the order the copy reads edges made together.
    static func ordered(_ position: Int) -> String { "e" + String(format: "%04d", position) }

    static func edge(_ id: String, _ from: String, _ to: String, _ type: String) -> Edge {
        Edge(
            id: id, fromId: from, toId: to, edgeType: type, properties: [:], version: 1,
            createdAt: "2026-01-02T03:04:05Z", updatedAt: "2026-01-02T03:04:05Z")
    }

    static func file(_ id: String, title: String, mime: String) -> Item {
        var item = ShellFixtures.item(id, title: title, type: "core.file")
        item.properties["mime_type"] = .string(mime)
        return item
    }
}

@MainActor
struct ItemDetailTests {
    @Test func theDetailHoldsTagsTheAskedPropertiesAndTheHeadings() async throws {
        var note = ShellFixtures.item("a", title: "Plan", body: "# One\ntext\n## Two\n", tags: ["favorite", "later"])
        note.properties["status"] = .string("open")
        note.properties["secret"] = .string("no")
        let rig = try Rig(items: [note])
        let detail = try #require(await rig.backend.detail(of: "a", properties: ["status", "missing"]))
        #expect(detail.tags == ["favorite", "later"])
        #expect(detail.isFavourite)
        #expect(detail.shownTags == ["later"])
        #expect(detail.properties.keys == ["status"])
        #expect(detail.headings == [MarkdownHeading(level: 1, text: "One"), MarkdownHeading(level: 2, text: "Two")])
    }

    private func copyRig(
        copy: Item = ShellFixtures.item("copy", title: "Plan", tags: ["conflicted-copy"]), original: Item? = nil,
        link: String? = "orig"
    ) throws -> Rig {
        try Rig(
            items: [copy] + (original.map { [$0] } ?? []),
            edges: link.map { [ReadFixtures.edge("e1", copy.id, $0, "derived-from")] } ?? [])
    }

    @Test func aConflictedCopyNamesItsOriginalWhereItIsHere() async throws {
        let rig = try copyRig(original: ShellFixtures.item("orig", title: "Plan"))
        let detail = try #require(await rig.backend.detail(of: "copy", properties: []))
        #expect(detail.conflictedCopyOf == .here(RelatedItem(id: "orig", title: "Plan", type: "core.note")))
    }

    @Test func aConflictedCopyWhoseOriginalIsInTheBinSaysSo() async throws {
        let rig = try copyRig(original: ShellFixtures.item("orig", title: "Plan", state: .trashed))
        #expect(try await rig.backend.detail(of: "copy", properties: [])?.conflictedCopyOf == .inBin)
    }

    @Test func aConflictedCopyWhoseOriginalIsNotOnThisMacSaysSo() async throws {
        let rig = try copyRig(original: nil)
        #expect(try await rig.backend.detail(of: "copy", properties: [])?.conflictedCopyOf == .notOnThisMac)
        let unlinked = try copyRig(original: nil, link: nil)
        #expect(try await unlinked.backend.detail(of: "copy", properties: [])?.conflictedCopyOf == .notOnThisMac)
    }

    @Test func aConflictedCopyInTheBinStillNamesItsOriginal() async throws {
        let rig = try copyRig(
            copy: ShellFixtures.item("copy", title: "Plan", state: .trashed, tags: ["conflicted-copy"]),
            original: ShellFixtures.item("orig", title: "Plan"))
        let detail = try #require(await rig.backend.detail(of: "copy", properties: []))
        #expect(detail.conflictedCopyOf == .here(RelatedItem(id: "orig", title: "Plan", type: "core.note")))

        let inBin = try copyRig(
            copy: ShellFixtures.item("copy", title: "Plan", state: .trashed, tags: ["conflicted-copy"]),
            original: ShellFixtures.item("orig", title: "Plan", state: .trashed))
        #expect(try await inBin.backend.detail(of: "copy", properties: [])?.conflictedCopyOf == .inBin)
    }

    @Test func anOrdinaryItemIsNoCopyEvenWithADerivedFromEdge() async throws {
        let rig = try copyRig(
            copy: ShellFixtures.item("copy", title: "Plan", tags: ["later"]),
            original: ShellFixtures.item("orig", title: "Plan"))
        #expect(try await rig.backend.detail(of: "copy", properties: [])?.conflictedCopyOf == nil)
    }

    @Test func aMarkThatCannotBeReadLeavesTheRestOfTheDetail() async throws {
        let rig = try copyRig(
            copy: ShellFixtures.item("copy", title: "Plan", tags: ["conflicted-copy", "x"]),
            original: ShellFixtures.item("orig", title: "Plan"))
        rig.reads.originalFails = true
        let detail = try #require(await rig.backend.detail(of: "copy", properties: []))
        #expect(detail.tags == ["conflicted-copy", "x"])
        #expect(detail.conflictedCopyOf == nil)
    }

    @Test func anItemTheCopyDoesNotHoldHasNoDetail() async throws {
        #expect(try await Rig().backend.detail(of: "nope", properties: []) == nil)
    }

    @Test func theTagsOfSeveralItemsAreReadTogetherAndAMissingItemHasNone() async throws {
        let rig = try Rig(items: [
            ShellFixtures.item("a", title: "One", tags: ["later"]),
            ShellFixtures.item("b", title: "Two", tags: ["favorite", "later"]),
            ShellFixtures.item("c", title: "Three"),
        ])
        let tags = try await rig.backend.tags(of: ["a", "b", "c", "nope"])
        #expect(tags == ["a": ["later"], "b": ["favorite", "later"], "c": []])
        #expect(try await rig.backend.tags(of: []) == [:])
    }

    @Test func linksAreGroupedByTheirKindAndDirection() async throws {
        let rig = try Rig(
            items: [
                ShellFixtures.item("a", title: "Host"), ShellFixtures.item("c", title: "Box"),
                ShellFixtures.item("m", title: "Mentioned"), ShellFixtures.item("r", title: "Mentions"),
                ShellFixtures.item("f", title: "Attached", type: "core.image"),
                ShellFixtures.item("p", title: "Project"), ShellFixtures.item("k", title: "Subtask"),
                ShellFixtures.item("t", title: "Thread", type: "core.conversation"),
            ],
            edges: [
                ReadFixtures.edge("e1", "a", "c", "in-collection"), ReadFixtures.edge("e2", "a", "m", "references"),
                ReadFixtures.edge("e3", "r", "a", "references"), ReadFixtures.edge("e4", "f", "a", "attached-to"),
                ReadFixtures.edge("e5", "p", "a", "parent-of"), ReadFixtures.edge("e6", "a", "k", "parent-of"),
                ReadFixtures.edge("e7", "a", "t", "in-thread"),
            ])
        let detail = try #require(await rig.backend.detail(of: "a", properties: []))
        func titles(_ kind: LinkKind, in detail: ItemDetail) -> [String?] {
            detail.links.first { $0.kind == kind }?.items.map(\.title) ?? []
        }
        #expect(titles(.parent, in: detail) == ["Project"])
        #expect(titles(.children, in: detail) == ["Subtask"])
        #expect(titles(.inCollection, in: detail) == ["Box"])
        #expect(titles(.inThread, in: detail) == ["Thread"])
        #expect(titles(.references, in: detail) == ["Mentioned"])
        #expect(titles(.referencedBy, in: detail) == ["Mentions"])
        #expect(titles(.attachments, in: detail) == ["Attached"])
        #expect(titles(.attachedTo, in: detail).isEmpty)
        #expect(
            detail.links.map(\.kind) == [
                .parent, .children, .inCollection, .inThread, .attachments, .references, .referencedBy,
            ])

        let box = try #require(await rig.backend.detail(of: "c", properties: []))
        #expect(titles(.contents, in: box) == ["Host"])
        #expect(box.links.map(\.kind) == [.contents])
    }

    @Test func aLinkInTheTextCountsOnceWithTheEdgeThatNamesTheSameItem() async throws {
        let rig = try Rig(
            items: [ShellFixtures.item("a", title: "Host"), ShellFixtures.item("m", title: "Mentioned")],
            edges: [ReadFixtures.edge("e1", "a", "m", "references")])
        rig.reads.links["a"] = BodyLinks(links: [
            BodyName(text: "[[Mentioned]]", name: "Mentioned", target: .item(id: "m")),
            BodyName(text: "[[Gone]]", name: "Gone", target: .missing),
            BodyName(text: "[[Host]]", name: "Host", target: .item(id: "a")),
        ])
        let detail = try #require(await rig.backend.detail(of: "a", properties: []))
        let mentioned = RelatedItem(id: "m", title: "Mentioned", type: "core.note")
        #expect(detail.links == [LinkGroup(kind: .references, items: [mentioned])])
    }

    @Test func aGroupShowsAFewItemsAndCountsTheRest() async throws {
        let members = (0..<8).map { ShellFixtures.item("m\($0)", title: "Member \($0)") }
        let rig = try Rig(
            items: [ShellFixtures.item("a", title: "Host")] + members,
            edges: members.indices.map { ReadFixtures.edge("e\($0)", "m\($0)", "a", "references") })
        let group = try #require(try await rig.backend.detail(of: "a", properties: [])?.links.first)
        #expect(group.kind == .referencedBy)
        #expect(group.items.count == MarfaShellBackend.mostLinked)
        #expect(group.more == 8 - MarfaShellBackend.mostLinked)
    }

    @Test func linksToItemsTheCopyDoesNotHoldNeverTakeAPlaceOrHideTheRest() async throws {
        let ghosts = (0..<7).map { "ghost\($0)" }
        let members = (0..<8).map { ShellFixtures.item("m\($0)", title: "Member \($0)") }
        let edges = (ghosts + members.map(\.id)).enumerated().map {
            ReadFixtures.edge(ReadFixtures.ordered($0), "a", $1, "references")
        }
        let rig = try Rig(items: [ShellFixtures.item("a", title: "Host")] + members, edges: edges)
        let group = try #require(try await rig.backend.detail(of: "a", properties: [])?.links.first)
        #expect(group.items.map(\.title) == (0..<5).map { "Member \($0)" })
        #expect(group.more == 3)
    }

    @Test func aGroupThatIsAllReadCountsItsRestExactly() async throws {
        let members = (0..<8).map { ShellFixtures.item("m\($0)", title: "Member \($0)") }
        let rig = try Rig(
            items: [ShellFixtures.item("a", title: "Host")] + members,
            edges: members.indices.map { ReadFixtures.edge("e\($0)", "a", "m\($0)", "references") })
        let group = try #require(try await rig.backend.detail(of: "a", properties: [])?.links.first)
        #expect(group.moreIsCounted)
    }

    @Test func aHubIsReadOnlyAsFarAsTheCapAndItsRestIsNotCountedAsExact() async throws {
        let reach = MarfaShellBackend.mostLinkChunks * MarfaShellBackend.linkChunk
        let members = (0..<8).map { ShellFixtures.item("m\($0)", title: "Member \($0)") }
        let ghosts = (0..<(reach + 20)).map { "ghost\($0)" }
        let edges = (members.map(\.id) + ghosts).enumerated().map {
            ReadFixtures.edge(ReadFixtures.ordered($0), "a", $1, "references")
        }
        let rig = try Rig(items: [ShellFixtures.item("a", title: "Host")] + members, edges: edges)
        let group = try #require(try await rig.backend.detail(of: "a", properties: [])?.links.first)
        #expect(group.items.count == MarfaShellBackend.mostLinked)
        #expect(group.more == 3)
        #expect(!group.moreIsCounted)

        // A collection's contents take a count read; where it cannot be answered, the group stays uncounted.
        let hub = edges.map { ReadFixtures.edge($0.id, $0.toId, "a", "in-collection") }
        let collection = try Rig(items: [ShellFixtures.item("a", title: "Host")] + members, edges: hub)
        let contents = try #require(try await collection.backend.detail(of: "a", properties: [])?.links.first)
        #expect(contents.kind == .contents)
        #expect(!contents.moreIsCounted)
    }

    @Test func anItemsHubOfEdgesThePanelDoesNotShowIsNeverRead() async throws {
        // The panel shows no `derived-from` edges and no outgoing `excerpt-of` edges.
        let hub = (0..<200).flatMap {
            [
                ReadFixtures.edge("x\($0)", "a", "n\($0)", "excerpt-of"),
                ReadFixtures.edge("y\($0)", "n\($0)", "a", "derived-from"),
                ReadFixtures.edge("z\($0)", "a", "n\($0)", "derived-from"),
            ]
        }
        let rig = try Rig(items: [ShellFixtures.item("a", title: "Host")], edges: hub)
        let detail = try #require(await rig.backend.detail(of: "a", properties: []))
        #expect(detail.links.isEmpty)
        #expect(!rig.reads.edgeReads.isEmpty)
        #expect(rig.reads.edgeReads.allSatisfy { $0.returned == 0 })
        #expect(!rig.reads.edgeReads.contains { $0.type == "derived-from" })
    }

    @Test func manyEdgesOfAShownTypeAreReadOnlyAsFarAsTheCapAndTheRestIsCounted() async throws {
        let reach = MarfaShellBackend.mostLinkChunks * MarfaShellBackend.linkChunk
        let members = (0..<(reach + 30)).map { ShellFixtures.item("m\($0)", title: "Member \($0)") }
        let edges = members.indices.map { ReadFixtures.edge("e\($0)", "m\($0)", "a", "excerpt-of") }
        let rig = try Rig(items: [ShellFixtures.item("a", title: "Book")] + members, edges: edges)
        // The count comes from a count read, not from the edges.
        rig.reads.totals[.init(id: "a", counted: .edge(edgeType: "excerpt-of"))] = members.count
        let group = try #require(try await rig.backend.detail(of: "a", properties: [])?.links.first)
        #expect(group.kind == .excerpts)
        #expect(group.items.count == MarfaShellBackend.mostLinked)
        #expect(group.more == members.count - MarfaShellBackend.mostLinked)
        #expect(group.moreIsCounted)
        let reads = rig.reads.edgeReads.filter { $0.type == "excerpt-of" }
        #expect(reads == [.init(type: "excerpt-of", limit: reach, returned: reach)])
        #expect(rig.reads.edgeReads.allSatisfy { $0.returned <= reach })
    }

    @Test func anOutgoingKindTakesItsRestFromTheCountOfOutgoingEdges() async throws {
        let members = (0..<8).map { ShellFixtures.item("m\($0)", title: "Member \($0)") }
        let ghosts = (0..<(MarfaShellBackend.mostEdgesRead + 20)).map { "ghost\($0)" }
        let edges = (members.map(\.id) + ghosts).enumerated().map {
            ReadFixtures.edge(ReadFixtures.ordered($0), "a", $1, "references")
        }
        let rig = try Rig(items: [ShellFixtures.item("a", title: "Host")] + members, edges: edges)
        rig.reads.totals[.init(id: "a", counted: .backref(edgeType: "references"))] = 400
        let group = try #require(try await rig.backend.detail(of: "a", properties: [])?.links.first)
        #expect(group.kind == .references)
        #expect(group.more == 400 - MarfaShellBackend.mostLinked)
        #expect(group.moreIsCounted)
    }

    @Test func itemsBeyondTheCapAreNeverReadSoTheyTakeNoPlace() async throws {
        let reach = MarfaShellBackend.mostLinkChunks * MarfaShellBackend.linkChunk
        let members = (0..<3).map { ShellFixtures.item("m\($0)", title: "Member \($0)") }
        let ghosts = (0..<reach).map { "ghost\($0)" }
        let edges = (ghosts + members.map(\.id)).enumerated().map {
            ReadFixtures.edge(ReadFixtures.ordered($0), "a", $1, "references")
        }
        let rig = try Rig(items: [ShellFixtures.item("a", title: "Host")] + members, edges: edges)
        #expect(try await rig.backend.detail(of: "a", properties: [])?.links.isEmpty == true)
    }

    @Test func aGroupOfOnlyMissingItemsIsNotShown() async throws {
        let rig = try Rig(
            items: [ShellFixtures.item("a", title: "Host")],
            edges: [ReadFixtures.edge("e1", "a", "ghost", "references")])
        #expect(try await rig.backend.detail(of: "a", properties: [])?.links.isEmpty == true)
    }

    @Test func anItemInTheBinStillHasADetail() async throws {
        let rig = try Rig(items: [ShellFixtures.item("a", title: "Plan", tags: ["x"])])
        _ = try await rig.fake.copy.items.delete("a")
        #expect(try await rig.backend.detail(of: "a", properties: [])?.tags == ["x"])
    }

    @Test func textLinksThatCannotBeReadLeaveTheRestOfTheDetail() async throws {
        let rig = try Rig(items: [ShellFixtures.item("a", title: "Host", tags: ["x"])])
        rig.reads.linksFail = true
        #expect(try await rig.backend.detail(of: "a", properties: [])?.tags == ["x"])
    }

    @Test func aCopyThatRefusesItsLinksStillGivesTheRestAndSaysTheyAreUnread() async throws {
        let marfa = try await CardCopy()
        let backend = try marfa.backend()
        let note = try await marfa.make("core.note", "Note")
        try await marfa.link(note, to: marfa.make(RowDetails.collectionType, "Trip"))
        #expect(try await backend.detail(of: note, properties: [])?.links.map(\.kind) == [.inCollection])

        try marfa.refuse(.links)
        let refused = try #require(await backend.detail(of: note, properties: ["title"]))
        #expect(refused.properties["title"] == "Note")
        #expect(refused.linksAreUnread)

        try marfa.refuse(.nothing)
        #expect(try await backend.detail(of: note, properties: [])?.linksAreUnread == false)
        await marfa.close()
    }
}

@MainActor
struct TranscriptReadTests {
    @Test func theTranscriptIsTheVTTFileDerivedFromTheRecording() async throws {
        let rig = try Rig(
            items: [
                ReadFixtures.file("rec", title: "Call", mime: "audio/mpeg"),
                ReadFixtures.file("notes", title: "Notes", mime: "application/pdf"),
                ReadFixtures.file("vtt", title: "Call.vtt", mime: "text/vtt"),
            ],
            edges: [
                ReadFixtures.edge("e1", "notes", "rec", "derived-from"),
                ReadFixtures.edge("e2", "vtt", "rec", "derived-from"),
            ])
        #expect(try await rig.backend.transcriptItem(of: "rec") == "vtt")
    }

    @Test func aRecordingWithNoTranscriptHasNone() async throws {
        let rig = try Rig(items: [ReadFixtures.file("rec", title: "Call", mime: "audio/mpeg")])
        #expect(try await rig.backend.transcriptItem(of: "rec") == nil)
    }
}

@MainActor
struct LinksRefusedTests {
    @Test func aTranscriptAskedForWhileTheCopyRefusesItsLinksIsFoundAfter() async throws {
        let marfa = try await CardCopy()
        let backend = try marfa.backend()
        let recording = try await marfa.make("core.note", "Call")
        let transcript = try await marfa.make("core.note", "Call.vtt", properties: ["mime_type": "text/vtt"])
        _ = try await marfa.copy.edges.create(from: transcript, to: recording, type: "derived-from")
        let found = try await marfa.askedWhileLinksAreRefused { try await backend.transcriptItem(of: recording) }
        #expect(found == transcript)
        await marfa.close()
    }

    @Test func aPictureInTheTextAskedForWhileTheCopyRefusesItsLinksIsFoundAfter() async throws {
        let marfa = try await CardCopy()
        let png = Data([1, 2, 3])
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        try png.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let name = file.lastPathComponent
        let note = try await marfa.make("core.note", "Note", properties: ["body": .string("![](\(name))")])
        _ = try await marfa.copy.items.attach(to: note, file: file, Attachment(mimeType: "image/png"))
        let document = MarfaDocument(
            id: note, copy: marfa.copy, keeper: RecordingKeeper(copy: marfa.copy), patience: .seconds(5))

        let picture = try await marfa.askedWhileLinksAreRefused { await document.picture(at: name) }
        #expect(picture == PictureBytes(data: png, mimeType: "image/png"))
        await marfa.close()
    }

    @Test func aPictureLookedForNoMoreIsNotWaitedForWhileTheCopyRefusesItsLinks() async throws {
        let marfa = try await CardCopy()
        let note = try await marfa.make("core.note", "Note", properties: ["body": .string("![](a.png)")])
        try marfa.refuse(.links)
        let document = MarfaDocument(
            id: note, copy: marfa.copy, keeper: RecordingKeeper(copy: marfa.copy), patience: .seconds(5))
        var hasEnded = false
        let looking = Task {
            _ = await document.picture(at: "a.png")
            hasEnded = true
        }
        #expect(!(await eventually(timeout: .milliseconds(200)) { hasEnded }))

        looking.cancel()

        #expect(await eventually { hasEnded })
        await marfa.close()
    }
}

@MainActor
struct MessageReadTests {
    private func row(_ id: String, author: String, text: String?, at: String, attachment: String? = nil) -> TableRow {
        var values: JSONObject = ["author": .string(author), "sent_at": .string(at)]
        if let text { values["text"] = .string(text) }
        if let attachment { values["attachment"] = .string(attachment) }
        return TableRow(id: id, values: values, updatedAt: at)
    }

    @Test func aPageOfMessagesCarriesTheirAuthorTextTimeAndAttachment() async throws {
        let rig = try Rig(items: [ReadFixtures.file("pic", title: "Photo", mime: "image/png")])
        rig.reads.rows["c"] = [
            TableRowPage(
                rows: [
                    row("r1", author: "Ana", text: "Hello", at: "2026-03-01T10:00:00Z"),
                    row("r2", author: "assistant", text: nil, at: "2026-03-01T10:01:00Z", attachment: "pic"),
                    row("r3", author: "Ana", text: "Odd", at: "not a time"),
                ], nextCursor: "1"),
            TableRowPage(rows: [row("r4", author: "Ana", text: "Later", at: "2026-03-01T10:02:00Z")]),
        ]
        let first = try await rig.backend.messages(of: "c", after: nil, limit: 3)
        #expect(first.messages.map(\.author) == ["Ana", "assistant", "Ana"])
        #expect(first.messages[0].text == "Hello")
        #expect(first.messages[0].sentAt == ItemDate.parse("2026-03-01T10:00:00Z")?.date)
        #expect(first.messages[1].text == nil)
        #expect(first.messages[1].attachment == RelatedItem(id: "pic", title: "Photo", type: "core.file"))
        #expect(first.messages[2].sentAt == nil)
        #expect(first.next == "1")

        let second = try await rig.backend.messages(of: "c", after: first.next, limit: 3)
        #expect(second.messages.map(\.id) == ["r4"])
        #expect(second.next == nil)
        #expect(rig.reads.rowsAsked == [nil, "1"])
        #expect(rig.reads.tablesAsked == ["messages", "messages"])
    }
}

@MainActor
struct TableReadTests {
    private func table(_ id: String, columns: JSONObject?, state: ItemState = .active) -> Item {
        var item = ShellFixtures.item(id, title: "Bills", type: "core.table", state: state)
        if let columns { item.properties["columns"] = .object(columns) }
        return item
    }

    @Test func aPageOfRowsHoldsTheDeclaredColumnsInOrderWithItemsByName() async throws {
        let columns = try JSONObject(
            json:
                #"{"item": {"type": "string"}, "amount": {"type": "number", "label": "Cost"}, "who": {"type": "item"}}"#
        )
        let rig = try Rig(items: [table("t", columns: columns), ShellFixtures.item("ana", title: "Ana")])
        rig.reads.rows["t"] = [
            TableRowPage(
                rows: [
                    TableRow(id: "r1", values: ["item": "Rent", "amount": 1450, "who": "ana"], updatedAt: "x"),
                    TableRow(id: "r2", values: ["item": "Gas"], updatedAt: "x"),
                ], nextCursor: "1"),
            TableRowPage(rows: [TableRow(id: "r3", values: ["item": "Water"], updatedAt: "x")]),
        ]
        let first = try await rig.backend.tableRows(of: "t", after: nil, limit: 2)
        #expect(first.columns.map(\.name) == ["Item", "Cost", "Who"])
        #expect(first.columns.map(\.isNumber) == [false, true, false])
        #expect(first.rows.map(\.id) == ["r1", "r2"])
        #expect(first.rows[0].cells == [.text("Rent"), .number(1450), .text("Ana")])
        #expect(first.rows[1].cells == [.text("Gas"), .empty, .empty])
        #expect(first.next == "1")

        let second = try await rig.backend.tableRows(of: "t", after: first.next, limit: 2)
        #expect(second.rows.map(\.id) == ["r3"])
        #expect(second.next == nil)
        #expect(rig.reads.rowsAsked == [nil, "1"])
        #expect(rig.reads.tablesAsked == ["table", "table"])
        #expect(rig.reads.columnsAsked == [["item", "amount", "who"], ["item", "amount", "who"]])
    }

    @Test func aTableInTheBinKeepsItsColumnsAndOneNotHeldCannotBeRead() async throws {
        let columns = try JSONObject(json: #"{"item": {"type": "string"}}"#)
        let rig = try Rig(items: [table("t", columns: columns, state: .trashed)])
        let page = try await rig.backend.tableRows(of: "t", after: nil, limit: 10)
        #expect(page.columns.map(\.name) == ["Item"], "A table in the Bin is not one that names no columns.")
        #expect(rig.reads.rowsAsked == [nil])

        await #expect(throws: DataError.notHereYet) {
            try await rig.backend.tableRows(of: "missing", after: nil, limit: 10)
        }
        #expect(rig.reads.rowsAsked == [nil])
    }

    @Test func aTableThatDeclaresNoColumnsHasNoRowsAndReadsNone() async throws {
        let rig = try Rig(items: [table("t", columns: nil)])
        let page = try await rig.backend.tableRows(of: "t", after: nil, limit: 10)
        #expect(page == TablePage(columns: [], rows: []))
        #expect(rig.reads.rowsAsked.isEmpty)
    }
}
