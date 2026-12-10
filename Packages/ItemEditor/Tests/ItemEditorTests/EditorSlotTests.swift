import TestSupport
import Testing

@testable import ItemEditor

/// The slot makes and starts a pane's editor, and a pane that goes closes it.
@MainActor
struct EditorSlotTests {
    @MainActor
    final class FakeEditor: ItemEditing {
        let name: String
        private(set) var closes = 0
        private(set) var started = false
        private(set) var stopped = false
        var holdsStop = false
        private var gate: CheckedContinuation<Void, Never>?

        init(_ name: String) { self.name = name }

        func start() async { started = true }

        func stop() async {
            if holdsStop { await withCheckedContinuation { gate = $0 } }
            stopped = true
        }

        func close() async {
            closes += 1
            await stop()
        }

        func release() {
            holdsStop = false
            gate?.resume()
            gate = nil
        }
    }

    @Test func openingMakesAndStartsTheEditor() async throws {
        let slot = EditorSlot<FakeEditor>()
        let editor = FakeEditor("A")

        await slot.open { editor }

        #expect(slot.editor === editor)
        #expect(editor.started)
        #expect(!editor.stopped)
    }

    @Test func openingMakesNoEditorWhenNoneCanBeMade() async throws {
        let slot = EditorSlot<FakeEditor>()

        await slot.open { nil }

        #expect(slot.editor == nil)
    }

    @Test func openingMakesNoEditorForATaskCancelledFirst() async throws {
        let slot = EditorSlot<FakeEditor>()
        var made = 0
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await slot.open {
                made += 1
                return FakeEditor("A")
            }
        }
        await task.value

        #expect(made == 0)
        #expect(slot.editor == nil)
    }

    @Test func aPaneThatGoesWhileTheNextOpensStopsOnlyItsOwnEditor() async throws {
        let first = FakeEditor("A")
        let firstSlot = EditorSlot<FakeEditor>()
        await firstSlot.open { first }
        first.holdsStop = true
        let secondSlot = EditorSlot<FakeEditor>()
        let second = FakeEditor("B")

        firstSlot.clear()
        await secondSlot.open { second }

        #expect(await eventually { first.closes == 1 })
        #expect(second.started)
        #expect(!second.stopped)
        #expect(!first.stopped, "The first editor is still saving while the second one is open.")
        first.release()
        #expect(await eventually { first.stopped })
        #expect(secondSlot.editor === second)
        #expect(!second.stopped)
    }

    @Test func clearingClosesTheEditorShown() async throws {
        let slot = EditorSlot<FakeEditor>()
        let first = FakeEditor("A")
        await slot.open { first }

        slot.clear()

        #expect(slot.editor == nil)
        #expect(await eventually { first.stopped })
        #expect(first.closes == 1, "A pane that goes closes its editor, which tells the person at once.")
    }

    @Test func clearingWithNoEditorDoesNothing() async throws {
        let slot = EditorSlot<FakeEditor>()
        slot.clear()
        #expect(slot.editor == nil)
    }
}
