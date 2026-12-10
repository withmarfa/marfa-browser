import BrowserCore
import Foundation
import Synchronization
import TestSupport
import Testing

@testable import ItemEditor

/// A document whose save answers that it is queued only once the editor has taken the save's settlement, as the data
/// layer's can when the Marfa answers just as its patience runs out.
///
/// The editor takes it when its job enters the queue, behind the save, or runs at once when the editor is wrong.
final class SettlingDocument: ItemDocument, Sendable {
    let base: FakeDocument
    /// The editor whose queue the save waits on, which the test gives once it has made it.
    private let waitedOn = Mutex<EditorSession?>(nil)

    init(_ base: FakeDocument) {
        self.base = base
        base.answer = .slow
    }

    func waits(on editor: EditorSession) { waitedOn.withLock { $0 = editor } }

    var id: String { base.id }

    func read() async throws -> ItemText? { try await base.read() }

    func save(_ edit: DocumentEdit, readAt version: Int64) async throws -> SaveOutcome {
        let outcome = try await base.save(edit, readAt: version)
        guard case .queued = outcome, let current = base.current, let editor = waitedOn.withLock({ $0 }) else {
            return outcome
        }
        let handled = base.handledSettlements
        base.settle(SaveSettlement(edit: edit, outcome: .saved(version: current.version)))
        await until {
            editor.waiting.contains(.settlement) || editor.running == .settlement
                || self.base.handledSettlements > handled
        }
        return outcome
    }

    func updates() -> AsyncStream<ItemText> { base.updates() }

    func settlements() -> AsyncStream<SaveSettlement> { base.settlements() }
}

/// Every state change of the session runs as one job on one serial queue, so no two overlap.
@MainActor
struct EditorSessionQueueTests {
    typealias Job = EditorSession.Job

    /// Two entry points that could run at once before they were jobs: `later` starts while `earlier` waits on the page
    /// or the document.
    struct Pair: Sendable, CustomTestStringConvertible {
        let earlier: Job
        let later: Job
        var testDescription: String { "\(later) waits for \(earlier)" }
    }

    /// Every pair of entry points that could overlap before the queue.
    ///
    /// A title offered again starts only from its own timer, so it is the earlier of each pair it is in. Showing the
    /// item's text is the person's choice, and is only the later one. A pass and another pass always ran one after
    /// the other, and so did two settlements, two updates and two changes in where the item stands, which each come
    /// one at a time from their own stream. Two flushes did not, nor two stops.
    nonisolated static let pairs: [Pair] = {
        let order: [Job] = [.titleRetry, .pass, .settlement, .update, .presence, .flush, .stop]
        var pairs: [Pair] = []
        for (index, earlier) in order.enumerated() {
            for later in order[(index + 1)...] { pairs.append(Pair(earlier: earlier, later: later)) }
            if earlier != .titleRetry { pairs.append(Pair(earlier: earlier, later: .showItemText)) }
        }
        pairs.append(Pair(earlier: .flush, later: .flush))
        pairs.append(Pair(earlier: .stop, later: .stop))
        return pairs
    }()

    /// An open editor with a page that draws a title, over a document that says where its item stands.
    @MainActor
    private struct Editor {
        let document: FakeDocument
        let presence: ReportingDocument
        let editor: EditorSession
        let page: TitlePage
        let gate = Gate()
        var tasks: [Task<Void, Never>] = []

        init(rescue: TextRescue) async {
            document = FakeDocument(item(title: "Plan", body: "Old"))
            // Each save's update is sent by the test, so no update waits on the queue unasked.
            document.tellsSaves = false
            presence = ReportingDocument(document)
            editor = session(presence, unsavedText: UnsavedText(), rescue: rescue)
            page = TitlePage()
            page.session = editor
            editor.attach(page)
            await editor.start()
        }

        var isIdle: Bool { editor.running == nil && editor.waiting.isEmpty }

        /// Starts `job` and leaves it waiting on ``gate`` in the middle of its work, holding the queue.
        mutating func hold(_ job: Job) async -> Bool {
            let (document, editor, page, gate) = (document, editor, page, gate)
            switch job {
            case .pass, .flush, .stop:
                document.answerGate = gate
                editor.bodyEdited("Typed")
                tasks.append(
                    Task {
                        switch job {
                        case .pass: await editor.save()
                        case .flush: _ = await editor.flush(.body)
                        default: await editor.stop()
                        }
                    })
                return await eventually { editor.running == job && document.saves.count == 1 }
            case .settlement:
                // A save answered with the version it was based on reads the item, to learn the version it made.
                document.readGate = gate
                let reads = document.reads
                document.settle(SaveSettlement(edit: DocumentEdit(body: "Old"), outcome: .saved(version: 1)))
                return await eventually { editor.running == job && document.reads == reads + 1 }
            case .update:
                page.whileOffered = { await gate.wait() }
                document.change(title: "Renamed elsewhere")
                return await eventually { editor.running == job && page.offered.count == 1 }
            case .presence:
                presence.report(.inBin)
                guard await eventually({ editor.phase == .inBin && isIdle }) else { return false }
                document.answerGate = gate
                editor.bodyEdited("Typed in the Bin")
                presence.report(.here)
                return await eventually { editor.running == job && document.saves.count == 1 }
            case .titleRetry:
                page.isComposing = true
                document.change(title: "Renamed elsewhere")
                guard await eventually({ page.offered.count == 1 && isIdle }) else { return false }
                page.isComposing = false
                page.whileOffered = { await gate.wait() }
                return await eventually { editor.running == job && page.offered.count == 2 }
            case .showItemText:
                return false
            }
        }

        /// Starts `job` while another holds the queue.
        mutating func start(_ job: Job) {
            let (document, presence, editor) = (document, presence, editor)
            switch job {
            case .pass: tasks.append(Task { await editor.save() })
            case .flush: tasks.append(Task { _ = await editor.flush(.title) })
            case .stop: tasks.append(Task { await editor.stop() })
            case .showItemText: tasks.append(Task { await editor.showItemText() })
            case .settlement:
                document.settle(SaveSettlement(edit: DocumentEdit(title: "Plan"), outcome: .saved(version: 1)))
            case .update:
                if let current = document.current { document.send(current) }
            case .presence: presence.report(.unavailable(reason: "The store can’t be read."))
            case .titleRetry: break
            }
        }

        func finish() async {
            gate.open()
            for task in tasks { await task.value }
        }
    }

    @Test(.timeLimit(.minutes(1)), arguments: pairs)
    func theLaterOfTwoJobsWaitsForTheEarlierToEnd(_ pair: Pair) async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        var open = await Editor(rescue: scratch.rescue)
        #expect(await eventually { open.isIdle && open.editor.canEdit })

        #expect(await open.hold(pair.earlier), "The earlier job waits in the middle of its work.")
        open.start(pair.later)

        #expect(await eventually { open.editor.waiting.contains(pair.later) }, "The later job waits its turn.")
        #expect(open.editor.running == pair.earlier, "The earlier job still runs.")
        await open.finish()
        #expect(await eventually { open.isIdle }, "The later job ran once the earlier one ended.")
        await open.editor.stop()
    }

    // MARK: Typing

    /// Typing never waits for the queue: what the page reports is the session's text at once.
    @Test(.timeLimit(.minutes(1)))
    func typingWhileASaveIsOutIsTheSessionsTextAtOnce() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        var open = await Editor(rescue: scratch.rescue)
        #expect(await open.hold(.pass))

        open.editor.bodyEdited("Typed, and more")
        open.editor.titleEdited("A new title")

        #expect(open.editor.body == "Typed, and more")
        #expect(open.editor.title == "A new title")
        #expect(open.editor.running == .pass)
        await open.finish()
        #expect(open.document.current?.body == "Typed", "The save that was out sent what was typed before it.")
        #expect(open.editor.body == "Typed, and more", "Its answer replaced nothing typed since.")
        #expect(open.editor.title == "A new title")
        await open.editor.stop()
    }

    // MARK: Traps

    /// A settlement that comes while its own save is still out waits for that save's answer.
    ///
    /// Taken first, the settlement finds nothing queued, and the save's answer then marks the text queued for good:
    /// every change made elsewhere is held back behind it from then on. Saves never wait for their settlements, so the
    /// save that is out ends, and the queue lets the settlement run.
    @Test(.timeLimit(.minutes(1)))
    func aSettlementThatComesWhileItsSaveIsOutWaitsForTheSavesAnswer() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = SettlingDocument(FakeDocument(item(body: "Old")))
        let editor = session(document, rescue: scratch.rescue)
        document.waits(on: editor)
        await editor.start()

        editor.bodyEdited("Mine")
        await editor.save()
        #expect(await eventually { document.base.handledSettlements == 1 }, "The settlement is taken after the save.")

        document.base.change(body: "Theirs")
        #expect(await eventually { editor.body == "Theirs" }, "Nothing is left queued to hold the change back.")
        #expect(editor.notices.isEmpty)
        #expect(scratch.files.isEmpty)
    }

    /// An item put back from the Bin saves what was typed while it was there, from inside the job that heard so.
    ///
    /// That job saves directly: waiting for a pass on the queue would wait for itself.
    @Test(.timeLimit(.minutes(1)))
    func anItemPutBackSavesFromInsideItsOwnJob() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        let presence = ReportingDocument(document)
        let editor = session(presence, rescue: scratch.rescue)
        await editor.start()
        presence.report(.inBin)
        #expect(await eventually { editor.phase == .inBin })
        editor.bodyEdited("Typed in the Bin")

        presence.report(.here)

        #expect(await eventually { document.current?.body == "Typed in the Bin" && editor.running == nil })
        #expect(editor.notices.isEmpty)
    }

    /// Stopping saves, and a flush saves, from inside their own jobs.
    @Test(.timeLimit(.minutes(1)))
    func aFlushAndAStopSaveFromInsideTheirOwnJobs() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        let editor = session(document, unsavedText: UnsavedText(), rescue: scratch.rescue)
        await editor.start()

        editor.bodyEdited("Flushed")
        #expect(await editor.flush(.body) == .kept)
        #expect(document.current?.body == "Flushed")
        editor.bodyEdited("Stopped")
        await editor.stop()
        #expect(document.current?.body == "Stopped")
    }

    /// A quit's flush answers within its time limit when the page cannot answer, and the page holds up no job while
    /// it does not answer.
    @Test(.timeLimit(.minutes(1)))
    func aFlushAnswersWithinItsTimeLimitWhenThePageCannotAnswer() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let unsaved = UnsavedText(timeout: .milliseconds(200))
        let document = FakeDocument(item(body: "Old"))
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        let page = FakePage()
        page.hold()
        await editor.start()
        editor.attach(page)
        editor.bodyEdited("Typed")

        let quit = await unsaved.flushAll(reportShown: true)

        #expect(quit.failures.map(\.reason) == ["It did not finish saving in time."])
        await editor.save()
        #expect(document.current?.body == "Typed", "A save runs while the page has not answered.")
        await page.release()
        #expect(await eventually { editor.running == nil && editor.waiting.isEmpty })
        await editor.stop()
        editor.detach(page)
    }

    /// A quit's flush answers within its time limit while a save ahead of it on the queue waits on the document.
    @Test(.timeLimit(.minutes(1)))
    func aFlushBehindASaveThatIsOutAnswersWithinItsTimeLimit() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let unsaved = UnsavedText(timeout: .milliseconds(200))
        let document = FakeDocument(item(body: "Old"))
        let gate = Gate()
        document.answerGate = gate
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        editor.bodyEdited("Typed")
        let saving = Task { await editor.save() }
        #expect(await eventually { document.saves.count == 1 })

        let quit = await unsaved.flushAll(reportShown: true)

        #expect(!quit.failures.isEmpty)
        #expect(quit.failures.allSatisfy { $0.reason == "It did not finish saving in time." })
        #expect(editor.running == .pass && editor.waiting.contains(.flush), "The flushes wait behind the save.")
        gate.open()
        await saving.value
        #expect(await eventually { editor.running == nil && editor.waiting.isEmpty })
        #expect(document.current?.body == "Typed")
        await editor.stop()
    }
}
