import AppKit
import BrowserCore
import Foundation
import TestSupport
import Testing
import WebKit

import enum Marfa.Tier

@testable import BrowserShell

@MainActor
private final class Typing {
    var isUndone = false

    /// Registers typing as a text view does: undoing it registers the redo.
    func type(into manager: UndoManager) {
        let grouping = !(manager.isUndoing || manager.isRedoing)
        if grouping { manager.beginUndoGrouping() }
        manager.registerUndo(withTarget: self) { typing in
            MainActor.assumeIsolated {
                typing.isUndone.toggle()
                typing.type(into: manager)
            }
        }
        manager.setActionName("Typing")
        if grouping { manager.endUndoGrouping() }
    }
}

@MainActor
struct UndoTests {
    @Test func withNoWindowEditUndoAndRedoAreDimmedAndSayPlainly() {
        let routing = UndoRouting(firstResponder: nil, items: nil)
        #expect(!routing.canUndo)
        #expect(!routing.canRedo)
        #expect(routing.undoTitle == ShellWords.undo.string)
        #expect(routing.redoTitle == ShellWords.redo.string)
    }

    private func rig() throws -> (Rig, UndoManager) {
        let rig = try Rig(world: [.make("a"), .make("b")])
        rig.model.sync()
        return (rig, rig.model.undoManager)
    }

    @Test(arguments: [
        (ItemAction.moveToBin, ItemAction.restore, "Move to Bin"),
        (.archive, .unarchive, "Archive"),
        (.restore, .moveToBin, "Restore"),
        (.unarchive, .archive, "Unarchive"),
    ])
    func theEditMenuUndoesAnActionAndRedoesIt(action: ItemAction, undoing: ItemAction, name: String) async throws {
        let (rig, manager) = try rig()
        await rig.model.apply(action, to: ["a"])
        #expect(manager.undoMenuItemTitle == "Undo \(name)")

        manager.undo()
        try await reach { rig.backend.applied.count == 2 }
        #expect(rig.backend.applied.last?.0 == undoing)
        #expect(manager.redoMenuItemTitle == "Redo \(name)")

        manager.redo()
        try await reach { rig.backend.applied.count == 3 }
        #expect(rig.backend.applied.last?.0 == action)
        #expect(manager.undoMenuItemTitle == "Undo \(name)")
    }

    @Test func theNoticesUndoLeavesNothingForCommandZ() async throws {
        let (rig, manager) = try rig()
        await rig.model.apply(.moveToBin, to: ["a"])
        let step = try #require(rig.model.notice?.undo)

        await rig.model.undo(step)

        #expect(rig.backend.applied.map(\.0) == [.moveToBin, .restore])
        #expect(!manager.canUndo)
    }

    @Test func commandZLeavesNothingForTheNoticesUndoAndTakesTheNoticeAway() async throws {
        let (rig, manager) = try rig()
        await rig.model.apply(.moveToBin, to: ["a"])
        let step = try #require(rig.model.notice?.undo)

        manager.undo()
        try await reach { rig.backend.applied.count == 2 }
        #expect(rig.model.notice == nil)
        await rig.model.undo(step)

        #expect(rig.backend.applied.map(\.0) == [.moveToBin, .restore])
    }

    @Test func aStepThatFailsIsToldAndOfferedAgain() async throws {
        let (rig, manager) = try rig()
        await rig.model.apply(.moveToBin, to: ["a"])
        rig.backend.failing = ["a"]

        manager.undo()
        try await reach { rig.model.notice?.kind == .problem }

        #expect(!manager.canRedo)
        #expect(manager.undoMenuItemTitle == "Undo Move to Bin")
    }

    @Test func aModelWithNoWindowStillUndoesFromTheNotice() async throws {
        let rig = try Rig(world: [.make("a")])
        rig.model.sync()
        await rig.model.apply(.archive, to: ["a"])
        let step = try #require(rig.model.notice?.undo)

        await rig.model.undo(step)

        #expect(rig.backend.applied.last?.0 == .unarchive)
    }

    @Test func actionsWithNoUndoRegisterNothing() async throws {
        let (rig, manager) = try rig()
        await rig.model.apply(.setTier(.feed), to: ["a"])
        await rig.model.apply(.addTag("x"), to: ["a"])
        #expect(!manager.canUndo)
    }

    // MARK: Failing for some items

    @Test func aStepThatFailsForSomeItemsIsOfferedAgainForOnlyThose() async throws {
        let rig = try Rig(world: [.make("a"), .make("b"), .make("c")])
        rig.model.sync()
        let manager = rig.model.undoManager
        await rig.model.apply(.moveToBin, to: ["a", "b", "c"])
        rig.backend.failing = ["b"]

        manager.undo()
        try await reach { rig.model.notice?.kind == .problem }
        #expect(rig.backend.applied.last?.1 == ["a", "b", "c"])
        #expect(!manager.canRedo)

        rig.backend.failing = []
        manager.undo()
        try await reach { rig.backend.applied.count == 3 }
        #expect(rig.backend.applied.last?.0 == .restore)
        #expect(rig.backend.applied.last?.1 == ["b"])
    }

    // MARK: Typing

    /// A manager like a window's, which typing registers on.
    private func typingManager() -> UndoManager {
        let manager = UndoManager()
        manager.groupsByEvent = false
        return manager
    }

    @Test func theItemStackAndTypingsNeverMixAndTypingsRedoSurvives() async throws {
        let (rig, items) = try rig()
        let window = typingManager()
        let typing = Typing()
        typing.type(into: window)
        window.undo()
        #expect(typing.isUndone)
        #expect(window.canRedo)

        await rig.model.apply(.moveToBin, to: ["a"])
        #expect(window.canRedo, "A Bin move registers nothing on the window's manager.")
        #expect(window.undoMenuItemTitle == "Undo")
        #expect(items.undoMenuItemTitle == "Undo Move to Bin")

        items.undo()
        try await reach { rig.backend.applied.count == 2 }
        #expect(window.canRedo)
        #expect(window.redoMenuItemTitle == "Redo Typing")
        #expect(items.redoMenuItemTitle == "Redo Move to Bin")
    }

    /// A web view the person types into, with the undo manager of its page.
    private final class EditorLike: WKWebView, TypingSurface {
        let typed = UndoManager()
        override var undoManager: UndoManager? { typed }
    }

    private func textView(editable: Bool) -> NSTextView {
        let text = NSTextView()
        text.isEditable = editable
        return text
    }

    @Test func theFocusTestCountsTextAndTheEditorsWebViewButNotAViewerWebView() {
        #expect(UndoRouting.holdsText(textView(editable: true)))
        #expect(!UndoRouting.holdsText(textView(editable: false)))
        #expect(UndoRouting.holdsText(EditorLike(frame: .zero, configuration: WKWebViewConfiguration())))
        #expect(!UndoRouting.holdsText(WKWebView(frame: .zero, configuration: WKWebViewConfiguration())))
        #expect(!UndoRouting.holdsText(nil))

        let editor = EditorLike(frame: .zero, configuration: WKWebViewConfiguration())
        let inner = NSView()
        editor.addSubview(inner)
        #expect(UndoRouting.holdsText(inner), "What the page draws in is still the page.")
    }

    @Test func theMenuNamesTheTextsUndoWhileTextHoldsTheKeyboardAndTheItemsOtherwise() async throws {
        let (rig, items) = try rig()
        await rig.model.apply(.moveToBin, to: ["a"])
        let editor = EditorLike(frame: .zero, configuration: WKWebViewConfiguration())
        editor.typed.groupsByEvent = false
        Typing().type(into: editor.typed)

        let typing = UndoRouting(firstResponder: editor, items: items)
        #expect(typing.undoTitle == "Undo Typing")
        #expect(typing.canUndo)
        #expect(!typing.canRedo, "The Bin move's redo is not offered to text.")

        let viewer = UndoRouting(
            firstResponder: WKWebView(frame: .zero, configuration: WKWebViewConfiguration()), items: items)
        #expect(viewer.undoTitle == "Undo Move to Bin")

        let list = UndoRouting(firstResponder: nil, items: items)
        #expect(list.undoTitle == "Undo Move to Bin")
        list.undo()
        try await reach { rig.backend.applied.count == 2 }
        #expect(list.redoTitle == "Redo Move to Bin")
        #expect(typing.holdsText && !list.holdsText)
    }

    /// A surface that keeps a history of its own, as the item editor's text does.
    private final class OwnHistory: WKWebView, TypingSurface {
        var history: TypingHistory?
        var typingHistory: TypingHistory? { history }
    }

    @Test func aSurfaceWithItsOwnHistoryIsFollowedInsteadOfTheViewsUndoManager() async throws {
        let (rig, items) = try rig()
        await rig.model.apply(.moveToBin, to: ["a"])
        let surface = OwnHistory(frame: .zero, configuration: WKWebViewConfiguration())
        var steps: [String] = []
        surface.history = TypingHistory(
            canUndo: true, canRedo: false, undo: { steps.append("undo") }, redo: { steps.append("redo") })

        let routing = UndoRouting(firstResponder: surface, items: items)
        #expect(routing.holdsText)
        #expect(routing.canUndo, "The page's history has something to undo.")
        #expect(!routing.canRedo, "Neither the view's undo manager nor the item stack says what Redo does.")
        #expect(routing.undoTitle == "Undo", "The item's Move to Bin is not what Undo does here.")
        routing.undo()
        routing.redo()
        #expect(steps == ["undo", "redo"])
        #expect(rig.backend.applied.count == 1, "The item stack was left alone.")

        let inner = NSView()
        surface.addSubview(inner)
        #expect(UndoRouting(firstResponder: inner, items: items).canUndo, "What the page draws in is still the page.")

        surface.history = TypingHistory(canUndo: false, canRedo: true, undo: {}, redo: {})
        let after = UndoRouting(firstResponder: surface, items: items)
        #expect(!after.canUndo)
        #expect(after.canRedo)
    }

    @Test func aSurfaceWithNoHistoryOfItsOwnStaysWithTheViewsUndoManager() async throws {
        let (rig, items) = try rig()
        await rig.model.apply(.moveToBin, to: ["a"])
        let surface = OwnHistory(frame: .zero, configuration: WKWebViewConfiguration())

        let routing = UndoRouting(firstResponder: surface, items: items)
        #expect(routing.holdsText)
        #expect(!routing.canUndo, "The view's own manager has nothing, as for a text field that was not typed in.")
    }

    @Test func aWindowWithNoModelHasNothingToUndoOutsideText() {
        let routing = UndoRouting(firstResponder: nil, items: nil)
        #expect(!routing.canUndo)
        #expect(!routing.canRedo)
        #expect(routing.undoTitle == "Undo")
        #expect(routing.redoTitle == "Redo")
    }
}
