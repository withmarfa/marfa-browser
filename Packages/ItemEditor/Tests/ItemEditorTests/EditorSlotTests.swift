import Testing

@testable import ItemEditor

/// Moving from item to item quickly leaves exactly one editor, and every other editor made is stopped.
@MainActor
struct EditorSlotTests {
    @MainActor
    final class FakeEditor: ItemEditing {
        let name: String
        private(set) var stops = 0
        private(set) var stopped = false
        var holdsStop = false
        private var waiting: [CheckedContinuation<Void, Never>] = []

        init(_ name: String) {
            self.name = name
        }

        func start() async {}

        func stop() async {
            stops += 1
            if holdsStop { await withCheckedContinuation { waiting.append($0) } }
            stopped = true
        }

        func release() {
            holdsStop = false
            for continuation in waiting { continuation.resume() }
            waiting = []
        }
    }

    @Test func movingOnTwiceWhileTheFirstEditorSavesLeavesOnlyTheLastEditor() async throws {
        let slot = EditorSlot<FakeEditor>()
        let first = FakeEditor("A")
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
        await Task.yield()
        first.release()
        await toB.value
        await toC.value

        #expect(made.map(\.name) == ["C"], "The cancelled move makes no editor.")
        #expect(slot.editor?.name == "C")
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
    }

    @Test func clearingStopsTheEditorShown() async throws {
        let slot = EditorSlot<FakeEditor>()
        let first = FakeEditor("A")
        await slot.show { first }

        slot.clear()

        #expect(slot.editor == nil)
        #expect(await eventually { first.stopped })
    }
}
