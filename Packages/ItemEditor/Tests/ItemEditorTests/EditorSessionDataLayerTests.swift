import BrowserCore
import Foundation
import Synchronization
import TestSupport
import Testing

@testable import ItemEditor

/// A document that says where its item stands, as the data layer's does, over a ``FakeDocument``.
///
/// Each new presence stream starts with where the item stands now. ``readError`` makes a read throw, as a read of an item
/// the copy has not filled yet does.
final class ReportingDocument: DocumentPresenceReporting, Sendable {
    private struct State {
        var now = DocumentPresence.here
        var feeds: [Feed<DocumentPresence>] = []
        var readError: (any Error)?
    }

    let base: FakeDocument
    private let state = Mutex(State())

    init(_ base: FakeDocument, presence: DocumentPresence = .here, readError: (any Error)? = nil) {
        self.base = base
        state.withLock {
            $0.now = presence
            $0.readError = readError
        }
    }

    var id: String { base.id }

    var readError: (any Error)? {
        get { state.withLock { $0.readError } }
        set { state.withLock { $0.readError = newValue } }
    }

    func read() async throws -> ItemText? {
        if let error = readError { throw error }
        return try await base.read()
    }

    func save(_ edit: DocumentEdit, readAt version: Int64) async throws -> SaveOutcome {
        try await base.save(edit, readAt: version)
    }

    func updates() -> AsyncStream<ItemText> { base.updates() }

    func settlements() -> AsyncStream<SaveSettlement> { base.settlements() }

    func presence() -> AsyncStream<DocumentPresence> {
        let feed = Feed<DocumentPresence>()
        let now = state.withLock { state in
            state.feeds.append(feed)
            return state.now
        }
        feed.send(now)
        return feed.stream
    }

    /// The fewest presences any reader of ``presence()`` has finished handling.
    var handledPresences: Int { state.withLock { $0.feeds.map(\.handled).min() ?? 0 } }

    /// The item now stands as `presence`, and every editor of it hears so.
    func report(_ presence: DocumentPresence) {
        let feeds = state.withLock { state in
            state.now = presence
            return state.feeds
        }
        for feed in feeds { feed.send(presence) }
    }
}

/// The editor over the data layer's documents: where an item stands, and what a save's answer leaves out.
@MainActor
struct EditorSessionDataLayerTests {
    struct NotFilled: Error, LocalizedError {
        var errorDescription: String? { "This is not on this Mac yet." }
    }

    @Test func anItemNotOnThisMacYetSaysSoAndOpensWhenItArrives() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = ReportingDocument(FakeDocument(item()), presence: .notHereYet, readError: NotFilled())
        let editor = session(document, rescue: scratch.rescue)

        await editor.start()

        #expect(await eventually { editor.phase == .notHereYet }, "Not “Can’t Open This Item”.")
        try await reach { document.handledPresences >= 1 }
        #expect(editor.phase == .notHereYet)
        document.readError = nil
        document.report(.here)
        #expect(await eventually { editor.phase == .ready })
        #expect(editor.title == "Plan")
    }

    @Test func aReadThatFailsForAnotherReasonSaysWhy() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = ReportingDocument(FakeDocument(item()), readError: FakeDocument.Failure())
        let editor = session(document, rescue: scratch.rescue)

        await editor.start()

        #expect(editor.phase == .unavailable("The connection dropped."))
    }

    @Test func anItemTheCopyCannotReadSaysWhyAndOpensOnceItCan() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = ReportingDocument(
            FakeDocument(item()), presence: .unavailable(reason: "The store can’t be read."),
            readError: FakeDocument.Failure())
        let editor = session(document, rescue: scratch.rescue)

        await editor.start()

        #expect(await eventually { editor.phase == .unavailable("The store can’t be read.") })
        document.readError = nil
        document.report(.here)
        #expect(await eventually { editor.phase == .ready })
        #expect(editor.title == "Plan")
    }

    @Test func anOpenItemTheCopyCannotReadForAMomentKeepsItsText() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = ReportingDocument(FakeDocument(item()))
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        #expect(await eventually { editor.phase == .ready })
        editor.title = "Plan, typed"

        document.report(.unavailable(reason: "The store can’t be read."))
        try await reach { document.handledPresences >= 2 }

        #expect(editor.phase == .ready)
        #expect(editor.title == "Plan, typed")
        #expect(editor.notices.isEmpty)
    }

    @Test func aSaveWhoseAnswerGivesNoVersionOfItsOwnBasesTheNextOnTheVersionItMade() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        document.answer = .serverWithoutVersion
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()

        editor.bodyEdited("A")
        await editor.save()
        editor.bodyEdited("AB")
        await editor.save()

        #expect(document.saves.map(\.readAt) == [1, 2])
        #expect(document.copies.isEmpty, "The second save is not taken for a conflict with the first.")
        #expect(document.current?.body == "AB")
    }

    @Test func aSaveAnsweredAsQueuedWhileOnlineSettlesAndTheNextBuildsOnIt() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        document.answer = .slow
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()

        editor.bodyEdited("A")
        await editor.save()
        #expect(await editor.flush(.body) == .kept, "Queued text is kept.")
        document.settle(SaveSettlement(edit: DocumentEdit(body: "A"), outcome: .saved(version: 1)))
        try await reach { document.handledSettlements >= 1 }
        #expect(editor.notices.isEmpty)

        document.answer = .server
        editor.bodyEdited("AB")
        await editor.save()

        #expect(document.saves.map(\.readAt) == [1, 2])
        #expect(document.copies.isEmpty)
        #expect(document.current?.body == "AB")
        #expect(editor.body == "AB")
        #expect(scratch.files.isEmpty)
    }
}
