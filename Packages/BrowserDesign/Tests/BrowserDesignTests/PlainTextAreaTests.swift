import AppKit
import SwiftUI
import Testing

@testable import BrowserDesign

@MainActor @Suite struct PlainTextAreaTests {
    private final class Held { var text = "" }

    private struct Rig {
        let held: Held
        let window: NSWindow
        let hosting: NSHostingView<PlainTextArea>
        let view: NSTextView
    }

    private func rig(
        text: String = "", usesSmartQuotes: Bool = false, checksSpelling: Bool = false,
        offersWritingTools: Bool = true, onEndEditing: (() -> Void)? = nil
    ) throws -> Rig {
        let held = Held()
        held.text = text
        let area = PlainTextArea(
            text: Binding(get: { held.text }, set: { held.text = $0 }), label: "Notes", fontSize: 13,
            usesSmartQuotes: usesSmartQuotes, checksSpelling: checksSpelling,
            offersWritingTools: offersWritingTools, onEndEditing: onEndEditing)
        let hosting = NSHostingView(rootView: area)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 120), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        let view = try #require(host(in: hosting)?.documentView as? NSTextView)
        return Rig(held: held, window: window, hosting: hosting, view: view)
    }

    private func host(in view: NSView) -> PlainTextArea.Host? {
        if let host = view as? PlainTextArea.Host { return host }
        return view.subviews.lazy.compactMap { host(in: $0) }.first
    }

    @Test func noSubstitutionChangesWhatIsTyped() throws {
        let rig = try rig()
        let view = rig.view
        #expect(!view.isAutomaticQuoteSubstitutionEnabled)
        #expect(!view.isAutomaticDashSubstitutionEnabled)
        #expect(!view.isAutomaticTextReplacementEnabled)
        #expect(!view.isAutomaticSpellingCorrectionEnabled)
        #expect(!view.isAutomaticLinkDetectionEnabled)
        #expect(!view.isAutomaticDataDetectionEnabled)
        #expect(!view.isAutomaticTextCompletionEnabled)
        #expect(!view.isContinuousSpellCheckingEnabled)
        #expect(!view.isRichText)
        #expect(!view.smartInsertDeleteEnabled)
    }

    @Test func writingToolsAreOffOnlyWhenAsked() throws {
        #expect(try rig().view.writingToolsBehavior != .none)
        #expect(try rig(offersWritingTools: false).view.writingToolsBehavior == .none)
    }

    @Test func typedQuotesAndDashesReachTheBindingAsTyped() throws {
        let rig = try rig()
        rig.view.insertText("say \"hi\" -- it's (c)", replacementRange: NSRange(location: 0, length: 0))
        #expect(rig.view.string.utf8.elementsEqual("say \"hi\" -- it's (c)".utf8))
        #expect(rig.held.text.utf8.elementsEqual("say \"hi\" -- it's (c)".utf8))
    }

    @Test func aFieldThatAsksForSmartQuotesAndSpellingGetsThem() throws {
        let rig = try rig(usesSmartQuotes: true, checksSpelling: true)
        #expect(rig.view.isAutomaticQuoteSubstitutionEnabled)
        #expect(rig.view.isAutomaticDashSubstitutionEnabled)
        #expect(rig.view.isContinuousSpellCheckingEnabled)
    }

    @Test func undoAfterTheTextIsReplacedFromOutsideDoesNotReachTheOldText() throws {
        let rig = try rig()
        rig.view.insertText("a long line of typed text", replacementRange: NSRange(location: 0, length: 0))
        #expect(rig.view.undoManager?.canUndo == true)

        rig.held.text = ""
        rig.hosting.rootView = PlainTextArea(
            text: Binding(get: { rig.held.text }, set: { rig.held.text = $0 }), label: "Notes", fontSize: 13,
            usesSmartQuotes: false, checksSpelling: false)
        rig.hosting.layoutSubtreeIfNeeded()
        #expect(rig.view.string.isEmpty)

        #expect(rig.view.undoManager?.canUndo != true)
        rig.view.undoManager?.undo()
        #expect(rig.view.string.isEmpty)
    }

    @Test func undoAndRedoReachTheBinding() throws {
        let rig = try rig()
        rig.view.insertText("typed", replacementRange: NSRange(location: 0, length: 0))
        #expect(rig.held.text == "typed")

        rig.view.undoManager?.undo()
        #expect(rig.view.string.isEmpty)
        #expect(rig.held.text.isEmpty)

        rig.view.undoManager?.redo()
        #expect(rig.view.string == "typed")
        #expect(rig.held.text == "typed")
    }

    @Test func theFieldSaysWhenItGivesUpTheKeyboard() throws {
        var left = 0
        let rig = try rig { left += 1 }
        #expect(rig.window.makeFirstResponder(rig.view))
        rig.view.insertText("typed", replacementRange: NSRange(location: 0, length: 0))
        #expect(left == 0)

        #expect(rig.window.makeFirstResponder(nil))

        #expect(left == 1)
    }
}
