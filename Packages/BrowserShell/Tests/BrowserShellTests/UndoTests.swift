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
        #expect(routing.undoTitle == Words.undo)
        #expect(routing.redoTitle == Words.redo)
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
        // The notice's button is pressed in a later event, when the group of the step's own event is closed.
        try await reach { manager.groupingLevel == 0 }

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

    @Test func aWindowWithNoModelHasNothingToUndoOutsideText() {
        let routing = UndoRouting(firstResponder: nil, items: nil)
        #expect(!routing.canUndo)
        #expect(!routing.canRedo)
        #expect(routing.undoTitle == "Undo")
        #expect(routing.redoTitle == "Redo")
    }
}
