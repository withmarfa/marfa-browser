import BrowserCore
import Foundation
import Observation

/// What the panel and the bar read about the open item beyond its row: its tags, properties, links and headings.
///
/// It keeps the last answer while it reads again, so the panel does not blink when the item changes under it.
@MainActor
@Observable
final class ItemDetailModel {
    private(set) var detail: ItemDetail?
    @ObservationIgnored private var request: (itemID: String, properties: [String])?
    @ObservationIgnored private var loadedBasis: Basis?

    /// What a read of the detail follows at once: a change to any of these reads again without waiting.
    // periphery:ignore - Equality compares each field, which tells SwiftUI when to run again.
    struct Basis: Hashable {
        var itemID: String
        var type: String?
        /// A tag change moves no time, so the tags are part of the basis.
        var tags: [String]
    }

    /// How long a change that only moves the item's `updated` time waits before the detail is read again, so typing
    /// reads it once a pause and not on every save.
    static let settleTime: Duration = .seconds(1)

    /// The detail of `itemID`, or `nil` while it is not the item this model last read, so a page moved to another item
    /// never shows the last one's.
    func detail(for itemID: String) -> ItemDetail? {
        // Read first, so a view that asks before the first read has begun still sees the answer arrive.
        let current = detail
        return request?.itemID == itemID ? current : nil
    }

    /// Reads the detail again after the item changed under the page.
    ///
    /// A change to `basis` reads at once. Where only the item's time moved, as it does with every save of its text, it
    /// waits `settle`, and a newer change cancels the wait. Links that could not be read are read again as the copy's
    /// links change, until they can be.
    func refresh(
        _ basis: Basis, properties: [String], from reader: any ItemReading & ItemCounting,
        settle: Duration = settleTime
    ) async {
        if loadedBasis == basis, detail != nil {
            try? await Task.sleep(for: settle)
            if Task.isCancelled { return }
        }
        await load(basis.itemID, properties: properties, from: reader)
        if !Task.isCancelled { loadedBasis = basis }
        guard detail?.linksAreUnread == true else { return }
        for await _ in reader.edgeChanges() {
            if Task.isCancelled { return }
            await load(basis.itemID, properties: properties, from: reader)
            if detail?.linksAreUnread != true { return }
        }
    }

    /// Reads the detail of one item.
    ///
    /// A different item first drops what the last one showed. A read of the same item that fails leaves what it showed;
    /// an item the copy does not hold shows none. Links that could not be read leave those it showed.
    func load(_ itemID: String, properties: [String], from reader: any ItemReading) async {
        if request?.itemID != itemID { detail = nil }
        request = (itemID, properties)
        do {
            var read = try await reader.detail(of: itemID, properties: properties)
            guard !Task.isCancelled, request?.itemID == itemID else { return }
            if read?.linksAreUnread == true, let detail {
                read?.links = detail.links
                read?.conflictedCopyOf = detail.conflictedCopyOf
            }
            detail = read
        } catch {
            // The last answer for this item stays: a read that failed says nothing about the item.
        }
    }

    /// Reads the same item again, after a change the page made.
    func reload(from reader: any ItemReading) async {
        guard let request else { return }
        await load(request.itemID, properties: request.properties, from: reader)
    }
}

/// The cues of the transcript of a recording, where the recording has one.
@MainActor
@Observable
final class TranscriptModel {
    private(set) var cues: [TranscriptCue] = []
    /// The ID of the cue being said, or `nil` between cues.
    private(set) var current: Int?

    /// Finds the transcript of `recordingID` and reads its cues; none where the recording has no transcript or the
    /// transcript cannot be read.
    func load(_ recordingID: String, reader: any ItemReading, files: any ItemFileAccess) async {
        cues = []
        current = nil
        guard let transcript = try? await reader.transcriptItem(of: recordingID),
            let url = try? await files.fileCopy(of: transcript)
        else { return }
        defer { ItemFileLoad.remove(url) }
        let read = await Self.cues(in: url)
        if !Task.isCancelled { cues = read }
    }

    /// Moves the highlighted cue to the one said at `time`.
    ///
    /// Nothing changes, and nothing is drawn again, while the same cue goes on.
    func follow(_ time: Double) {
        let found = WebVTT.current(in: cues, at: time)
        if found != current { current = found }
    }

    @concurrent private static func cues(in url: URL) async -> [TranscriptCue] {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= WebVTT.mostBytes, let data = try? Data(contentsOf: url) else { return [] }
        return WebVTT.cues(in: String(decoding: data, as: UTF8.self))
    }
}

/// A page of what an item holds beyond its row, such as a conversation's messages or a table's rows.
protocol ReadPage: Sendable {
    associatedtype Element: Identifiable & Sendable
    var elements: [Element] { get }
    /// What to pass as `after` for the next page, or `nil` when there are no more.
    var next: String? { get }
}

extension MessagePage: ReadPage {
    var elements: [ConversationMessage] { messages }
}

extension TablePage: ReadPage {
    var elements: [TablePage.Row] { rows }
}

/// The messages of the open conversation, a page at a time.
typealias ConversationModel = PagedReads<MessagePage>
/// The rows of the open table, a page at a time.
typealias TableModel = PagedReads<TablePage>

extension PagedReads where Page == MessagePage {
    convenience init() {
        self.init { reader, id, after, limit in try await reader.messages(of: id, after: after, limit: limit) }
    }

    var messages: [ConversationMessage] { elements }
}

extension PagedReads where Page == TablePage {
    convenience init() {
        self.init { reader, id, after, limit in try await reader.tableRows(of: id, after: after, limit: limit) }
    }

    /// The columns the table declares, as the last page read named them.
    var columns: [CardTable.Column] { latest?.columns ?? [] }
    var rows: [TablePage.Row] { elements }
}

/// What an item holds beyond its row, read a page at a time, never the whole of it.
@MainActor
@Observable
final class PagedReads<Page: ReadPage> {
    typealias Read = @MainActor (any ItemReading, _ itemID: String, _ after: String?, _ limit: Int) async throws -> Page

    enum State: Equatable {
        case loading
        case ready
        case failed
    }

    /// How many one read asks for.
    static var pageSize: Int { 100 }

    private(set) var elements: [Page.Element] = []
    /// The last page read.
    private(set) var latest: Page?
    private(set) var state: State = .loading
    private(set) var hasMore = false
    private(set) var isLoadingMore = false
    @ObservationIgnored private let read: Read
    @ObservationIgnored private var cursor: String?
    @ObservationIgnored private var itemID: String?
    /// Counts the reads from the first page, so a page read for more that a newer read has passed is not added.
    @ObservationIgnored private var generation = 0

    init(read: @escaping Read) {
        self.read = read
    }

    /// Reads from the first page, as many as were shown, or for an item not yet shown, up to the first page that holds
    /// any.
    ///
    /// What is already shown stays until the new pages replace it, and a reload never cuts it back to its first page.
    func load(_ itemID: String, from reader: any ItemReading) async {
        generation += 1
        if self.itemID != itemID {
            self.itemID = itemID
            elements = []
            latest = nil
            state = .loading
        }
        let wanted = elements.count
        do {
            var read: [Page.Element] = []
            var last: Page?
            var next: String?
            repeat {
                let page = try await self.read(reader, itemID, next, Self.pageSize)
                read += page.elements
                last = page
                next = page.next
            } while next != nil && (read.isEmpty || read.count < wanted)
            guard !Task.isCancelled, self.itemID == itemID else { return }
            elements = read
            latest = last
            cursor = next
            hasMore = next != nil
            state = .ready
        } catch {
            if !Task.isCancelled, self.itemID == itemID, elements.isEmpty { state = .failed }
        }
    }

    /// Reads the page after the last one shown.
    func more(from reader: any ItemReading) async {
        guard let itemID, let after = cursor, !isLoadingMore else { return }
        let started = generation
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page = try await read(reader, itemID, after, Self.pageSize)
            guard !Task.isCancelled, self.itemID == itemID, generation == started else { return }
            elements += page.elements
            latest = page
            cursor = page.next
            hasMore = page.next != nil
        } catch {
            // The button stays, so the person can try again.
        }
    }
}
