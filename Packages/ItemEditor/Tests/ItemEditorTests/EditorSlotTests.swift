import Testing

@testable import ItemEditor

/// Moving from item to item quickly leaves exactly one editor, and every other editor made is stopped.
@MainActor
struct EditorSlotTests {
    /// How the callers of a held stop wait, and so the order they go on in once it ends.
    enum Waiting: CaseIterable, Sendable {
        /// On one stopping task, as `EditorModel.stop()` does, in the order the runtime chooses.
        case onOneTask
        case firstInFirstOut
        case lastInFirstOut
    }

    @MainActor
    final class FakeEditor: ItemEditing {
        let name: String
        let waiting: Waiting
        private(set) var stops = 0
        private(set) var closes = 0
        private(set) var started = false
        private(set) var stopped = false
        var holdsStop = false
        private var stopping: Task<Void, Never>?
        private var gate: CheckedContinuation<Void, Never>?
        private var callers: [CheckedContinuation<Void, Never>] = []

        init(_ name: String, waiting: Waiting = .onOneTask) {
            self.name = name
            self.waiting = waiting
        }

        func start() async {
            started = true
        }

        func stop() async {
            stops += 1
            switch waiting {
            case .onOneTask:
                if stopping == nil {
                    stopping = Task {
                        if holdsStop { await withCheckedContinuation { gate = $0 } }
                        stopped = true
                    }
                }
                await stopping?.value
            case .firstInFirstOut, .lastInFirstOut:
                if holdsStop { await withCheckedContinuation { callers.append($0) } }
                stopped = true
            }
        }

        func close() async {
            closes += 1
            await stop()
        }

        func release() {
            holdsStop = false
            gate?.resume()
            gate = nil
            let order = waiting == .lastInFirstOut ? callers.reversed() : callers
            for caller in order { caller.resume() }
            callers = []
        }
    }

    @Test(arguments: Waiting.allCases)
    func movingOnTwiceWhileTheFirstEditorSavesLeavesOnlyTheLastEditor(_ waiting: Waiting) async throws {
        let slot = EditorSlot<FakeEditor>()
        let first = FakeEditor("A", waiting: waiting)
        await slot.show { first }
        first.holdsStop = true
        var made: [FakeEditor] = []

        let toB = Task {
            await slot.show {
                let editor = FakeEditor("B")
                made.append(editor)
                return editor
            }
        }
        #expect(await eventually { first.stops == 1 })
        toB.cancel()
        let toC = Task {
            await slot.show {
                let editor = FakeEditor("C")
                made.append(editor)
                return editor
            }
        }
        #expect(await eventually { first.stops == 2 })
        first.release()
        await toB.value
        await toC.value

        #expect(made.map(\.name) == ["C"], "The cancelled move makes no editor.")
        #expect(slot.editor?.name == "C", "The cancelled move stops nothing the newer move made.")
        #expect(slot.editor?.started == true)
        #expect(slot.editor?.stopped == false)
        #expect(first.stopped)
        for editor in made where editor !== slot.editor {
            #expect(editor.stopped, "An editor made and passed over is stopped.")
        }
    }

    @Test func anEditorMadeBeforeAMoveWasCancelledIsStoppedByTheNextMove() async throws {
        let slot = EditorSlot<FakeEditor>()
        let first = FakeEditor("A")
        await slot.show { first }
        let second = FakeEditor("B")
        let toB = Task { await slot.show { second } }
        await toB.value
        toB.cancel()

        let third = FakeEditor("C")
        await slot.show { third }

        #expect(first.stopped)
        #expect(second.stopped)
        #expect(slot.editor === third)
        #expect(first.closes == 1, "Leaving an item closes its editor, which tells the person at once.")
    }

    @Test func clearingClosesTheEditorShown() async throws {
        let slot = EditorSlot<FakeEditor>()
        let first = FakeEditor("A")
        await slot.show { first }

        slot.clear()

        #expect(slot.editor == nil)
        #expect(await eventually { first.stopped })
        #expect(first.closes == 1, "A pane that goes closes its editor, which tells the person at once.")
    }
}
