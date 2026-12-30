import BrowserCore
import Foundation
import Observation
import TestSupport

import enum Marfa.Completeness
import enum Marfa.CopyConnection
import enum Marfa.ItemState
import enum Marfa.JSONValue
import enum Marfa.MarfaError
import struct Marfa.SearchExcerpt
import enum Marfa.Tier

@testable import BrowserShell

/// A listing over rows in memory that counts what the shell asks of it.
@MainActor
@Observable
final class FakeListing: ItemListing {
    var query: ItemQuery
    var rows: [ItemRow]
    /// A count to report in place of the rows', for a list too long to build.
    var fixedCount: Int?
    var completeness: Completeness = .complete
    var isLoading = false
    var error: (any Error)?
    var connection: CopyConnection = .following
    /// The version of each row, which is 1 for a row not named.
    var versions: [String: Int64] = [:]
    var hasMore = false

    @ObservationIgnored private(set) var rowReads: Set<Int> = []
    @ObservationIgnored private(set) var idReads = 0
    @ObservationIgnored private(set) var prefetched: [Range<Int>] = []
    @ObservationIgnored private(set) var queries: [ItemQuery] = []

    init(query: ItemQuery = ItemQuery(), rows: [ItemRow] = []) {
        self.query = query
        self.rows = rows
    }

    /// Lists only the first `count` items so far, as a long list does while it reads the rest.
    func listFirst(_ count: Int) {
        fixedCount = count
        completeness = .partial
        isLoading = true
    }

    /// Lists all `count` items, as a long list does once it has read them.
    func listAll(_ count: Int) {
        fixedCount = count
        completeness = .complete
        isLoading = false
    }

    var count: Int { fixedCount ?? rows.count }

    func id(at index: Int) -> String? {
        idReads += 1
        if fixedCount != nil { return (0..<count).contains(index) ? "id-\(index)" : nil }
        return rows.indices.contains(index) ? rows[index].id : nil
    }

    /// Whether the rows are read.
    ///
    /// While `false` the listing knows its IDs and holds no row, as while it reads again.
    var rowsAreRead = true

    func row(at index: Int) -> ItemRow? {
        guard rowsAreRead, rows.indices.contains(index) else { return nil }
        rowReads.insert(index)
        return rows[index]
    }

    func version(at index: Int) -> Int64? {
        id(at: index).map { versions[$0] ?? 1 }
    }

    func updated(at index: Int) -> Date? {
        id(at: index).map { _ in rows.indices.contains(index) ? rows[index].updated : .distantPast }
    }

    func prefetch(_ visible: Range<Int>) { prefetched.append(visible) }

    /// The rows a new query selects, when the listing reads again as its query changes, as the live list does.
    @ObservationIgnored var rowsForQuery: (@MainActor (ItemQuery) -> [ItemRow])?

    func change(to query: ItemQuery) {
        queries.append(query)
        self.query = query
        if let rowsForQuery { rows = rowsForQuery(query) }
    }

    /// What reading the list again changes, such as the rows a delete took.
    @ObservationIgnored var onRefresh: (@MainActor (FakeListing) -> Void)?

    func refresh() async { onRefresh?(self) }
}

/// A source that makes a ``FakeListing`` for each query and keeps it, so a test reaches the listing the shell made.
@MainActor
final class FakeSource: ItemListingSource {
    private(set) var made: [FakeListing] = []
    /// The listings made for a place, each with the place.
    private(set) var placed: [(place: Place, listing: FakeListing)] = []
    /// The rows the Marfa's own Bin holds, which the copy may not: the world's binned rows unless a test names others.
    var serverBin: [ItemRow]?
    /// Every row the Marfa holds.
    ///
    /// A listing for one item holds that item's row when it is here.
    var world: [ItemRow] = []
    /// A count to give the listing of the list shown, for a test of a long list.
    var longList: Int?
    /// The IDs each tag is on, which a query that names tags selects from.
    var tagged: [String: Set<String>] = [:]
    /// The IDs of the rows that are parts of another, which a query that leaves parts out does not select.
    var parts: Set<String> = []
    /// The rows a query selects, where a test answers it itself; `nil` leaves it to the world.
    var answer: ((ItemQuery) -> [ItemRow]?)?

    /// Whether a listing's rows follow its query as it changes, which a listing of the live copy does.
    var rereadsOnChange = false

    func listing(for query: ItemQuery) -> any ItemListing {
        let listing = FakeListing(query: query, rows: answer?(query) ?? rows(for: query))
        if rereadsOnChange { listing.rowsForQuery = { [unowned self] in answer?($0) ?? rows(for: $0) } }
        if let longList, Self.withoutParts(query.filters.filter).filter == nil, query.filters.tier == nil,
            query.filters.types == nil
        {
            listing.fixedCount = longList
        }
        made.append(listing)
        return listing
    }

    func listing(for place: Place, narrowedBy query: ItemQuery) -> any ItemListing {
        guard place == .bin else { return listing(for: query) }
        let listing = FakeListing(query: query, rows: serverBin ?? world.filter { $0.state == .trashed })
        made.append(listing)
        placed.append((place, listing))
        return listing
    }

    /// The rows an item query selects: the world's rows named in its filter, or all of them, less the parts where it
    /// leaves them out.
    private func rows(for query: ItemQuery) -> [ItemRow] {
        let (filter, leavesPartsOut) = Self.withoutParts(query.filters.filter)
        let world = leavesPartsOut ? world.filter { !parts.contains($0.id) } : world
        guard let filter else {
            let states = query.filters.states ?? [.active]
            return world.filter { states.contains($0.state) }
        }
        let tags = query.filters.tags
        return world.filter { row in
            filter.contains("\"\(row.id)\"") && tags.allSatisfy { tagged[$0]?.contains(row.id) == true }
        }
    }

    /// `filter` without the condition that leaves parts out, and whether it held it.
    static func withoutParts(_ filter: String?) -> (filter: String?, leavesPartsOut: Bool) {
        guard let filter else { return (nil, false) }
        if filter == PlaceQuery.partsLeftOut { return (nil, true) }
        let suffix = " AND \(PlaceQuery.partsLeftOut)"
        guard filter.hasSuffix(suffix) else { return (filter, false) }
        return (String(filter.dropLast(suffix.count)), true)
    }

    /// The listing the shell made for the item with this ID.
    func itemListing(_ id: String) -> FakeListing? {
        made.last { $0.query.filters.filter == "id eq \"\(id)\"" }
    }
}

/// A backend that records what the shell asks of it.
@MainActor
final class FakeBackend: ShellBackend {
    var instanceID = "instance-a"
    var typeList: [TypeEntry] = [
        TypeEntry(id: "core.note", label: "Note", plural: "Notes"),
        TypeEntry(id: "core.file", label: "File", plural: "Files", isFile: true),
    ]
    var applied: [(ItemAction, [String])] = []
    var failing: Set<String> = []
    var fileURL: URL?
    /// Copies served for particular items, in place of `fileURL`.
    var fileURLs: [String: URL] = [:]
    /// A gate the next file copy waits at before it answers, for a file still coming to this Mac.
    var holdNextFileCopy: AsyncStream<Void>?
    private(set) var fileCopiesAsked: [String] = []
    var added: [URL] = []
    var searched: [String] = []
    /// The tier each search looked in.
    var searchedTiers: [Tier?] = []
    /// What a search for particular words finds, in place of one hit.
    var searchHits: [String: [FoundItem]] = [:]
    /// Words whose search fails.
    var searchFails: Set<String> = []
    /// While set, each search waits until ``releaseSearches()``.
    var holdsSearches = false
    private var waitingSearches: [CheckedContinuation<Void, Never>] = []
    /// What each type asks of a new item, by type; a type not named asks for nothing.
    var forms: [String: NewItemForm] = [:]
    var formError: (any Error)?
    /// The drafts made, in order.
    private(set) var made: [NewItemDraft] = []
    var makeError: (any Error)?
    var parentRefusal: String?
    /// Holds the next make until the stream yields.
    var holdNextMake: AsyncStream<Void>?
    /// The collection each added file was to join.
    private(set) var addedTo: [String?] = []
    /// Files, by name, that fail to add.
    var failingFiles: Set<String> = []
    /// What a file in ``failingFiles`` fails with.
    var failingFileError: any Error = FakeFailure()
    var joinRefusal: String?
    /// Whether the Marfa holds each file's bytes, by name; a file not named is not held.
    var fileCopies: [String: FileCopies] = [:]
    var copiesOffline = false
    /// How many checks of copies answer before the Marfa can no longer be reached, or `nil` for no limit.
    var copiesAnswerFirst: Int?
    private(set) var copiesAsked: [[URL]] = []
    /// Holds the next file added until the stream yields.
    var holdNextAddFile: AsyncStream<Void>?
    /// What a change to a property answers, and what was asked of it.
    var propertyAnswer: PropertyWrite = .saved
    /// Answers given in turn before ``propertyAnswer``.
    var propertyAnswers: [PropertyWrite] = []
    var propertiesSet: [(name: String, value: JSONValue?, itemID: String, version: Int64)] = []
    /// A gate the next change to a property waits at, after it is logged and before it answers.
    var holdNextProperty: AsyncStream<Void>?
    var tagList: [TagUse] = []
    var detail: ItemDetail?
    /// Details served for particular items, in place of `detail`.
    var details: [String: ItemDetail] = [:]
    var detailFails = false
    var detailAsked: [(id: String, properties: [String])] = []
    /// The IDs each read of several items' tags asked for.
    var tagsAsked: [[String]] = []
    var transcriptID: String?
    var messagePages: [String?: MessagePage] = [:]
    var messagesFail = false
    /// The cursors the messages were asked after, in order.
    private(set) var messagesAsked: [String?] = []
    /// A gate a read of the messages after a cursor waits at before it answers.
    var messageGates: [String?: AsyncStream<Void>] = [:]
    /// Each page of a table's rows, by the cursor it is read after.
    var tablePages: [String?: TablePage] = [:]
    var tableFails = false
    private(set) var tableAsked: [(cursor: String?, limit: Int)] = []

    /// How many days the Bin keeps an item, or `nil` for a setting that cannot be read.
    var retention: Int?

    func binRetentionDays() async -> Int? { retention }

    /// The date the Marfa gives each item in the Bin, by the item's ID, and the items each request named.
    var deletionDates: [String: Date] = [:]
    private(set) var datesAsked: [[String]] = []
    /// What a request for the dates throws while it is set.
    var datesFailure: (any Error)?
    /// Holds back the answer to each request for the dates, which is worked out as the request is made.
    var datesGate: AsyncStream<Void>?

    func binDeletionDates(of itemIDs: [String]) async throws -> [String: Date] {
        datesAsked.append(itemIDs)
        let (failure, dates) = (datesFailure, deletionDates.filter { itemIDs.contains($0.key) })
        if let datesGate { for await _ in datesGate { break } }
        if let failure { throw failure }
        return dates
    }

    /// What the catalog reads throw while it is set.
    var catalogFailure: (any Error)?
    private var catalogListeners: [AsyncStream<CatalogChange>.Continuation] = []
    private(set) var edgeListeners: [AsyncStream<Void>.Continuation] = []
    /// How many times each part of the catalog was read.
    private(set) var typeReads = 0
    private(set) var viewReads = 0
    private(set) var tagReads = 0

    func types() async throws -> [TypeEntry] {
        typeReads += 1
        if let catalogFailure { throw catalogFailure }
        return typeList
    }
    /// Whether a read of the views finds the copy whole.
    var viewsAreWhole = true

    func views() async throws -> SavedViews {
        viewReads += 1
        if let catalogFailure { throw catalogFailure }
        return SavedViews(viewList, isWhole: viewsAreWhole)
    }
    func query(forView id: String) async -> SavedViewQuery? { nil }
    /// Gates the next reads of the tags wait at, one for each read in order.
    ///
    /// They let reads finish out of order. A read answers with the tags it found when it started.
    var tagGates: [AsyncStream<Void>] = []

    func tags() async throws -> [TagUse] {
        tagReads += 1
        if let catalogFailure { throw catalogFailure }
        let found = tagList
        if !tagGates.isEmpty {
            for await _ in tagGates.removeFirst() { break }
        }
        return found
    }

    /// A stream of its own, which begins with everything, as a copy's does.
    func catalogChanges() -> AsyncStream<CatalogChange> {
        let (stream, continuation) = AsyncStream.makeStream(of: CatalogChange.self)
        continuation.yield(.all)
        catalogListeners.append(continuation)
        return stream
    }

    /// Tells every stream the catalog changed.
    func changeCatalog(_ change: CatalogChange) {
        for listener in catalogListeners { listener.yield(change) }
    }

    func edgeChanges() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self)
        edgeListeners.append(continuation)
        return stream
    }

    /// Tells every stream an edge changed.
    func changeEdges() {
        for listener in edgeListeners { listener.yield() }
    }

    /// How many streams of changes are open.
    var openCatalogStreams: Int { catalogListeners.count }

    func webURL(of itemID: String) -> URL? { nil }

    /// A gate each change waits at before it answers, for a test of a request made while one is out.
    var applyGate: AsyncStream<Void>?

    /// The items a change finds already as asked, such as one another device moved.
    var alreadyThere: Set<String> = []

    func apply(_ action: ItemAction, to ids: [String]) async -> BatchResult {
        applied.append((action, ids))
        if let applyGate { for await _ in applyGate { break } }
        return BatchResult(
            failures: ids.filter(failing.contains).map { .init(id: $0, reason: "No.") },
            unchanged: ids.filter { alreadyThere.contains($0) && !failing.contains($0) })
    }

    /// What goes to the Bin with any items named, as the server would list it.
    var takenWithDelete: [DeletePreview.Taken] = []
    /// What asking the server what a delete takes throws.
    var previewError: (any Error)?
    /// The items the server says cannot be deleted, with why.
    var refusedOnPreview: [String: String] = [:]
    /// A gate each preview waits at before it reads, for a test of a second request made while the first is read.
    var previewGate: AsyncStream<Void>?
    /// A gate a long preview or delete waits at after its first request.
    var groupGate: AsyncStream<Void>?
    /// How many items one request names, as the server allows.
    var groupSize = 20
    private(set) var previewed: [[String]] = []
    private(set) var deleted: [DeletePreview] = []

    private func groups(_ ids: [String]) -> [[String]] {
        stride(from: 0, to: ids.count, by: groupSize).map { Array(ids[$0..<min($0 + groupSize, ids.count)]) }
    }

    func deletePreview(of ids: [String], progress: (Int) -> Void) async throws -> DeletePreview {
        previewed.append(ids)
        if let previewGate { for await _ in previewGate { break } }
        if let previewError { throw previewError }
        let named = ids.filter { refusedOnPreview[$0] == nil }
        var read = 0
        for (index, group) in groups(named).enumerated() {
            try Task.checkCancellation()
            read += group.count
            progress(read)
            if index == 0, let groupGate { for await _ in groupGate { break } }
        }
        return DeletePreview(
            named: named, taken: takenWithDelete,
            plans: groups(named).map { DeletePlan(entries: $0.map { .init(id: $0) }) },
            refused: ids.compactMap { id in refusedOnPreview[id].map { .init(id: id, reason: $0) } })
    }

    /// Whether a delete waits for a copy that never fills, until its task is cancelled.
    var waitsForCopy = false

    func delete(_ preview: DeletePreview, progress: (DeleteStep) -> Void) async -> BatchResult {
        deleted.append(preview)
        if waitsForCopy {
            progress(.waitingForCopy)
            while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
            return BatchResult(failures: preview.named.map { .init(id: $0, reason: "Stopped.") })
        }
        var failures: [BatchResult.Failure] = []
        var done = 0
        for (index, group) in groups(preview.named).enumerated() {
            if Task.isCancelled {
                failures += group.map { .init(id: $0, reason: "Stopped.") }
                continue
            }
            failures += group.filter(failing.contains).map { .init(id: $0, reason: "No.") }
            done += group.count
            progress(.dealtWith(done))
            if index == 0, let groupGate { for await _ in groupGate { break } }
        }
        let unchanged = preview.named.filter { alreadyThere.contains($0) && !failing.contains($0) }
        return BatchResult(failures: failures, unchanged: unchanged)
    }

    /// The items the Bin no longer holds, with why.
    var refusedOnPurgePlan: [String: String] = [:]
    private(set) var purgePlanned: [[PurgePlan.Item]] = []
    private(set) var purged: [PurgePlan] = []

    func purgePlan(of shown: [PurgePlan.Item]) async -> PurgePlan {
        purgePlanned.append(shown)
        return PurgePlan(
            items: shown.filter { refusedOnPurgePlan[$0.id] == nil },
            refused: shown.compactMap { item in refusedOnPurgePlan[item.id].map { .init(id: item.id, reason: $0) } })
    }

    /// A gate each purge waits at before it answers, for a test of a request made while one is out.
    var purgeGate: AsyncStream<Void>?

    func purge(_ plan: PurgePlan) async -> BatchResult {
        purged.append(plan)
        if let purgeGate { for await _ in purgeGate { break } }
        return BatchResult(failures: plan.items.map(\.id).filter(failing.contains).map { .init(id: $0, reason: "No.") })
    }

    // MARK: ItemOrganising

    /// The saved views the backend lists.
    var viewList: [NamedItem] = []
    /// Why every organising write is refused, or `nil` to let it through.
    var organiseRefusal: String?
    var savedViews: [(title: String, query: ItemQuery, key: String)] = []
    /// The idempotency key of each try at saving a view, refused ones included.
    var viewKeys: [String] = []
    var deletedViews: [String] = []
    var collectionsMade: [String] = []
    /// The item ID of each try at making a collection, refused ones included.
    var collectionIDs: [String] = []
    var renamedCollections: [(id: String, title: String, version: Int64)] = []
    var addresses: [URL] = []
    /// The title each new bookmark was made with.
    var addressTitles: [String] = []
    /// The item ID of each try at adding a web address, refused ones included.
    var addressIDs: [String] = []
    /// The items the organising writes made, by the ID each was sent with; a second send with one makes nothing more.
    private var madeIDs: Set<String> = []
    var changedTypes: [(id: String, type: String, fields: [String: String])] = []
    /// What each type asks for, by the type's identifier.
    var fieldsByType: [String: [RequiredField]] = [:]
    /// What each item is, by its ID; an item missing here is read as a note at version 1 called by its ID.
    var bases: [String: ItemBasis] = [:]
    /// What reading an item's basis throws.
    var basisError: (any Error)?
    /// A gate every organising write waits at before it is made, for a test of a quit while one is under way.
    var writeGate: AsyncStream<Void>?
    /// How many organising writes have reached the gate.
    private(set) var writesStarted = 0

    private func refuse() async throws {
        writesStarted += 1
        if let writeGate { for await _ in writeGate { break } }
        if let organiseRefusal { throw FakeRefusal(reason: organiseRefusal) }
    }

    func saveView(titled title: String, as query: ItemQuery, idempotencyKey: String) async throws -> NamedItem {
        viewKeys.append(idempotencyKey)
        try await refuse()
        savedViews.append((title, query, idempotencyKey))
        let view = NamedItem(id: "view-\(savedViews.count)", title: title)
        viewList.append(view)
        return view
    }

    /// A gate deleting a view waits at before it answers, for a test of a request made while one is out.
    var deleteViewGate: AsyncStream<Void>?

    func deleteView(_ id: String) async throws {
        try await refuse()
        if let deleteViewGate { for await _ in deleteViewGate { break } }
        deletedViews.append(id)
        viewList.removeAll { $0.id == id }
    }

    func createCollection(titled title: String, id: String) async throws {
        collectionIDs.append(id)
        try await refuse()
        guard !madeIDs.contains(id) else { return }
        madeIDs.insert(id)
        collectionsMade.append(title)
    }

    func basis(of itemID: String) async throws -> ItemBasis {
        if let basisError { throw basisError }
        return bases[itemID] ?? ItemBasis(type: "core.note", title: itemID, version: 1)
    }

    func renameCollection(_ id: String, to title: String, at version: Int64) async throws {
        try await refuse()
        renamedCollections.append((id, title, version))
    }

    func addWebAddress(_ address: URL, titled title: String, id: String) async throws {
        addressIDs.append(id)
        try await refuse()
        guard !madeIDs.contains(id) else { return }
        madeIDs.insert(id)
        addresses.append(address)
        addressTitles.append(title)
    }

    /// The bookmarks the backend holds, by the address each holds.
    var bookmarksByAddress: [String: NamedItem] = [:]

    func bookmark(holding address: WebAddress) async throws -> NamedItem? {
        address.spellings.lazy.compactMap { self.bookmarksByAddress[$0] }.first
    }

    /// The title of each page, by its address; a page not named has none, as offline.
    var pageTitles: [String: String] = [:]
    /// A gate every title read waits at, for a page that is slow or never answers.
    var titleGate: AsyncStream<Void>?
    private(set) var titlesAsked: [URL] = []

    func pageTitle(of address: URL) async -> String? {
        titlesAsked.append(address)
        if let titleGate { for await _ in titleGate { break } }
        return pageTitles[address.absoluteString]
    }

    func fieldsNeeded(by type: String, for itemID: String) async throws -> [RequiredField] {
        try await refuse()
        return fieldsByType[type] ?? []
    }

    func changeType(of itemID: String, to type: String, supplying fields: [String: String]) async throws {
        try await refuse()
        changedTypes.append((itemID, type, fields))
    }

    func form(for type: String) async throws -> NewItemForm {
        if let formError { throw formError }
        return forms[type] ?? NewItemForm(bodyField: "body")
    }

    func make(_ draft: NewItemDraft) async throws -> MadeItem {
        if let gate = holdNextMake {
            holdNextMake = nil
            for await _ in gate { break }
        }
        if let makeError { throw makeError }
        made.append(draft)
        return MadeItem(id: "made-\(made.count)", parentRefusal: parentRefusal)
    }

    func addFile(_ file: URL, to collection: String?) async throws -> AddedFile {
        if let gate = holdNextAddFile {
            holdNextAddFile = nil
            for await _ in gate { break }
        }
        if failingFiles.contains(file.lastPathComponent) { throw failingFileError }
        added.append(file)
        addedTo.append(collection)
        return AddedFile(id: "file-\(added.count)", collectionRefusal: joinRefusal)
    }

    func copies(of files: [URL]) async throws -> [FileCopies] {
        copiesAsked.append(files)
        if copiesOffline { throw FakeFailure() }
        if let copiesAnswerFirst, copiesAsked.count > copiesAnswerFirst { throw FakeFailure() }
        return files.map { fileCopies[$0.lastPathComponent] ?? .notHeld }
    }

    func search(_ text: String, in tier: Tier?, limit: Int) async throws -> [FoundItem] {
        searched.append(text)
        searchedTiers.append(tier)
        if holdsSearches { await withCheckedContinuation { waitingSearches.append($0) } }
        if searchFails.contains(text) { throw MarfaError.noServer(message: "") }
        return searchHits[text]
            ?? [FoundItem(row: .make("hit"), excerpt: SearchExcerpt(runs: [.init(text: "…", isMatch: false)]))]
    }

    /// The searches made among some types, each with its types.
    private(set) var typeSearches: [(text: String, types: Set<String>)] = []

    func search(_ text: String, types: Set<String>, limit: Int) async throws -> [FoundItem] {
        typeSearches.append((text, types))
        return Array((searchHits[text] ?? []).filter { types.contains($0.row.type) }.prefix(limit))
    }

    /// Lets every held search answer.
    func releaseSearches() {
        let waiting = waitingSearches
        waitingSearches = []
        for search in waiting { search.resume() }
    }

    func setProperty(_ name: String, to value: JSONValue?, of itemID: String, readAt version: Int64) async
        -> PropertyWrite
    {
        propertiesSet.append((name, value, itemID, version))
        if let gate = holdNextProperty {
            holdNextProperty = nil
            for await _ in gate { break }
        }
        return propertyAnswers.isEmpty ? propertyAnswer : propertyAnswers.removeFirst()
    }

    func fileCopy(of itemID: String) async throws -> URL? {
        fileCopiesAsked.append(itemID)
        if let gate = holdNextFileCopy {
            holdNextFileCopy = nil
            for await _ in gate { break }
        }
        return fileURLs[itemID] ?? fileURL
    }

    var thumbnailList: [String: ItemThumbnail] = [:]
    private(set) var thumbnailsAsked: [String] = []
    /// How many items of each type the Marfa counts, or `nil` for a Marfa that cannot be reached.
    var typeCountList: [String: Int]?
    private(set) var typeCountsAsked: [ItemQuery] = []

    func thumbnail(of itemID: String) async throws -> ItemThumbnail? {
        thumbnailsAsked.append(itemID)
        return thumbnailList[itemID]
    }

    func cardMap(of place: CardPlace, size: CGSize, scale: CGFloat, dark: Bool) async -> ItemThumbnail? { nil }

    func cardPicture(of file: CardFile, mimeType: String, size: CGSize, scale: CGFloat, download: Bool) async
        -> CardFilePicture
    { .none }

    func typeCounts(for query: ItemQuery) async throws -> [String: Int] {
        typeCountsAsked.append(query)
        guard let typeCountList else { throw FakeFailure() }
        return typeCountList
    }

    func detail(of itemID: String, properties: [String]) async throws -> ItemDetail? {
        detailAsked.append((itemID, properties))
        if detailFails { throw FakeFailure() }
        return details[itemID] ?? detail
    }

    func tags(of itemIDs: [String]) async throws -> [String: [String]] {
        tagsAsked.append(itemIDs)
        if detailFails { throw FakeFailure() }
        return Dictionary(
            itemIDs.compactMap { id in (details[id] ?? detail).map { (id, $0.tags) } }, uniquingKeysWith: { a, _ in a })
    }

    func transcriptItem(of recordingID: String) async throws -> String? { transcriptID }

    func messages(of conversationID: String, after cursor: String?, limit: Int) async throws -> MessagePage {
        messagesAsked.append(cursor)
        if let gate = messageGates[cursor] { for await _ in gate { break } }
        if messagesFail { throw FakeFailure() }
        return messagePages[cursor] ?? MessagePage(messages: [])
    }

    func tableRows(of tableID: String, after cursor: String?, limit: Int) async throws -> TablePage {
        tableAsked.append((cursor, limit))
        if tableFails { throw FakeFailure() }
        return tablePages[cursor] ?? TablePage(columns: [], rows: [])
    }
}

struct FakeFailure: Error {}

/// What a test of the model needs: the model and the doubles under it.
@MainActor
struct Rig {
    let model: ShellModel
    let marfa: MarfaModel
    let source: FakeSource
    let backend: FakeBackend
    let hub: NavigationHub
    let preferences: AppPreferences
    let defaults: UserDefaults

    /// Its list of unsaved text waits as long as a slow run can need, so a save that is refused is refused for the reason
    /// the test gives, never for the time limit.
    init(
        world: [ItemRow] = [], parts: Set<String> = [], place: Place = .allItems, instance: String = "instance-a",
        defaults: UserDefaults? = nil,
        panes: PaneProviders = PaneProviders(), unsavedText: UnsavedText = UnsavedText(timeout: .seconds(120)),
        shortcut: @escaping @MainActor (BrowserCommand) -> CommandShortcut? = { $0.defaultShortcut },
        catalogGather: Duration = .milliseconds(20),
        catalogPause: @escaping MarfaCatalog.Pause = { try? await Task.sleep(for: $0) },
        rowPatience: Duration = .seconds(1), changes: any ChangeReading = NoChanges()
    ) throws {
        let defaults = try defaults ?? ScratchDefaults.make("shell-tests")
        self.defaults = defaults
        source = FakeSource()
        source.world = world
        source.parts = parts
        backend = FakeBackend()
        backend.instanceID = instance
        hub = NavigationHub(place: place)
        preferences = AppPreferences(defaults: defaults)
        let services = BrowserServices(
            listings: source, unsavedText: unsavedText, navigation: hub,
            preferences: preferences, commands: CommandCatalog(BrowserCommand.foundation, BrowserShell.commands),
            panes: panes, changes: changes, shortcut: shortcut)
        marfa = MarfaModel(
            services: services, backend: backend, defaults: defaults, gatherCatalogFor: catalogGather,
            catalogPause: catalogPause)
        model = ShellModel(marfa: marfa, rowPatience: rowPatience)
    }

    /// Another window of the same Marfa: its own shell model on the same `MarfaModel`.
    init(sharing other: Rig) {
        source = other.source
        backend = other.backend
        hub = other.hub
        preferences = other.preferences
        defaults = other.defaults
        marfa = other.marfa
        model = ShellModel(marfa: other.marfa)
    }
}

extension ItemRow {
    static func make(
        _ id: String, title: String? = nil, type: String = "core.note", tier: Tier? = .library,
        state: ItemState = .active,
        updated: Date = Date(timeIntervalSince1970: 1_000_000)
    ) -> ItemRow {
        ItemRow(
            id: id, title: title ?? "Item \(id)", type: type, tier: tier, state: state, sourceName: nil,
            created: updated,
            updated: updated, occurred: updated)
    }
}

/// A write the backend refused, with the reason to show.
struct FakeRefusal: LocalizedError {
    let reason: String
    var errorDescription: String? { reason }
}
