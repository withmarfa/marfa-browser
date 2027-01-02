import BrowserCore
import Foundation
import Synchronization
import TestSupport
import Testing
import WebKit

@testable import ItemEditor

/// What Edit > Undo and Redo follow while the editor's page holds the keyboard.
@MainActor
struct EditorHistoryTests {
    private func openController(_ text: String) async throws -> (EditorPageController, Box) {
        let controller = EditorPageController(
            folder: try #require(ItemEditor.pageFolder), itemID: "item-1", flushLimit: .seconds(120))
        let box = Box()
        controller.handlers.changed = { text, _ in box.text = text }
        controller.show(text)
        #expect(await controller.loaded(timeout: .seconds(60)) == .nothing)
        return (controller, box)
    }

    /// The text the app last heard of.
    @MainActor private final class Box {
        var text: String?
    }

    @Test func aPictureInsertedByScriptIsUndoneAndRedoneThroughTheHistoryTheMenuReads() async throws {
        let (controller, heard) = try await openController("Some text\n")
        defer { controller.teardown() }
        #expect(controller.typingHistory?.canUndo == false, "Nothing has been done yet.")

        let placed = await controller.insertPictures([PlacedPicture(reference: "a.png", alt: "a")], at: .zero)
        #expect(placed)
        #expect(await eventually { controller.typingHistory?.canUndo == true })
        #expect(await eventually { heard.text?.contains("a.png") == true })

        controller.typingHistory?.undo()
        #expect(await eventually { heard.text?.contains("a.png") == false }, "Undo took the picture out.")
        #expect(await eventually { controller.typingHistory?.canRedo == true })

        controller.typingHistory?.redo()
        #expect(await eventually { heard.text?.contains("a.png") == true }, "Redo put it back.")
    }

    @Test func theTitleFieldKeepsItsOwnUndoWhileItHoldsTheKeyboard() async throws {
        let (controller, _) = try await openController("Some text\n")
        defer { controller.teardown() }
        #expect(controller.typingHistory != nil)

        _ = try await controller.webView.callAsyncJavaScript(
            "webkit.messageHandlers.host.postMessage({ type: 'titleFocus', focused: true })",
            arguments: [:], in: nil, contentWorld: .page)
        #expect(await eventually { controller.typingHistory == nil }, "The title's undo is WebKit's own.")

        _ = try await controller.webView.callAsyncJavaScript(
            "webkit.messageHandlers.host.postMessage({ type: 'titleFocus', focused: false })",
            arguments: [:], in: nil, contentWorld: .page)
        #expect(await eventually { controller.typingHistory != nil })
    }

    @Test func aPageThatTakesNoInputOffersNoHistory() async throws {
        let (controller, _) = try await openController("Some text\n")
        defer { controller.teardown() }
        controller.webView.lock()
        #expect(controller.typingHistory == nil)
    }

    @Test func theWebViewAnswersWithTheControllersHistory() async throws {
        let (controller, _) = try await openController("Some text\n")
        defer { controller.teardown() }
        #expect(controller.webView.typingHistory != nil)
    }

    @Test func aChangeOfHistoryTellsTheMenu() async throws {
        let (controller, _) = try await openController("Some text\n")
        defer { controller.teardown() }
        let told = Mutex(0)
        let observer = NotificationCenter.default.addObserver(
            forName: .typingHistoryDidChange, object: controller.webView, queue: .main
        ) { _ in told.withLock { $0 += 1 } }
        defer { NotificationCenter.default.removeObserver(observer) }

        _ = await controller.insertPictures([PlacedPicture(reference: "a.png", alt: "a")], at: .zero)
        #expect(await eventually { told.withLock { $0 } > 0 }, "The menu reads the history again.")
    }
}
