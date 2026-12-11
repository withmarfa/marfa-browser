import BrowserCore
import Foundation
import TestSupport
import Testing
import WebKit

@testable import ItemEditor

/// Runs the real page in a web view that is never shown, with no window and nothing on screen.
@MainActor
struct EditorPageTests {
    /// Markdown of exactly `count` characters, made of headings, lists, marks, links and tables, as a long item is.
    ///
    /// It counts the text as it grows, since counting a long string's characters reads all of it, and the tests that
    /// build one share the main actor with every other test.
    static func markdown(characters count: Int, structured: Bool = true) -> String {
        var text = ""
        var length = 0
        var n = 0
        while length < count {
            n += 1
            let piece =
                structured
                ? "## Section \(n)\n\nA paragraph with **bold**, *italic*, `code`, a [[Plan]] and a [site](https://example.com/\(n)).\n\n"
                    + "- first point \(n)\n- second point\n\n| Name | Value |\n| --- | --- |\n| Plan\\|Label | \(n) |\n\n"
                : "Paragraph \(n) of plain writing, about as long as a few lines of a note. It has commas, a second sentence and a third, so that it reads like a person wrote it and not like a list of numbers. It ends here.\n\n"
            text += piece
            length += piece.count
        }
        return String(text.prefix(count))
    }

    /// Returns once the page has run the zero-delay timers it had queued.
    ///
    /// A report the page was going to make from one of them has reached the app by then, since the page's messages
    /// arrive in order.
    ///
    /// A page that is not in a window draws no frames, so this waits for none.
    static func letThePageRunItsTurns(_ controller: EditorPageController) async throws {
        _ = try await controller.webView.callAsyncJavaScript(
            """
            await new Promise((done) => setTimeout(done, 0))
            await new Promise((done) => setTimeout(done, 0))
            return true
            """, arguments: [:], in: nil, contentWorld: .page)
    }

    /// Waits until the page holds the text it was given and answers that it has nothing to report.
    private func settle(_ controller: EditorPageController) async -> PageHandOver<HandedOverText>? {
        await controller.loaded(timeout: .seconds(120))
    }

    @Test(arguments: [true, false])
    func aBodyOfAMillionCharactersOpensAndIsLeftAlone(structured: Bool) async throws {
        let folder = try #require(ItemEditor.pageFolder)
        let controller = EditorPageController(folder: folder, itemID: "item-1", flushLimit: .seconds(120))
        defer { controller.teardown() }
        var reported: [String] = []
        var trouble: [String] = []
        controller.handlers.changed = { text, _ in reported.append(text) }
        controller.handlers.failed = { trouble.append($0) }
        controller.handlers.pageLost = { trouble.append("The page process ended.") }

        // The page and its engine start with a small text, so the time below is the long text's own.
        controller.show("Start")
        #expect(await settle(controller) == .nothing)

        let body = Self.markdown(characters: 1_000_000, structured: structured)
        #expect(body.count == 1_000_000)
        let clock = ContinuousClock()
        let started = clock.now
        controller.show(body)
        // The page answers the load once it holds the new text.
        let shown = await eventually(timeout: .seconds(120)) { controller.showsText }
        let opened = shown ? started.duration(to: clock.now) : nil
        let held = await settle(controller)
        let elapsed = started.duration(to: clock.now)
        print(
            "Opening a \(structured ? "structured" : "plain") body of 1,000,000 characters: the page held it after \(String(describing: opened)); the page then confirmed it had nothing unreported after \(elapsed)."
        )
        #expect(opened != nil)

        #expect(held == .nothing, "The page holds exactly the text it was given: there is nothing to save.")
        try await Self.letThePageRunItsTurns(controller)
        #expect(reported.isEmpty, "The page never reported a change to text nobody touched.")
        #expect(trouble.isEmpty)
        #expect(await settle(controller) == .nothing)
        #expect(elapsed < speedLimit(.seconds(30), ci: .seconds(90)))
    }

    @Test func aBodyTheEditorOpenedIsGivenBackByteForByte() async throws {
        let folder = try #require(ItemEditor.pageFolder)
        let controller = EditorPageController(folder: folder, itemID: "item-1", flushLimit: .seconds(60))
        defer { controller.teardown() }
        let body =
            "# Title  \r\n\r\ntext with trailing spaces   \r\n\r\n\u{00E9} and e\u{0301}\r\n\r\n- [ ] task\r\n\r\n\r\n"
        controller.show(body)
        #expect(await settle(controller) == .nothing)

        let text = try await controller.webView.callAsyncJavaScript(
            "return \(EditorPageFunction.markdown.expression)", arguments: EditorPageFunction.markdown.named([]) ?? [:],
            in: nil, contentWorld: .page)

        #expect(text == nil || text is NSNull, "The page says the text is as it was given.")
    }

    @Test(.timeLimit(.minutes(3)))
    func textHandedOverBeforeThePageTookNewerTextCarriesTheShowingItWasTypedInto() async throws {
        let folder = try #require(ItemEditor.pageFolder)
        let controller = EditorPageController(folder: folder, itemID: "item-1", flushLimit: .seconds(60))
        defer { controller.teardown() }
        var reported: [String] = []
        controller.handlers.changed = { text, _ in reported.append(text) }
        let typedOn = controller.show("Milk\n")
        #expect(await settle(controller) == .nothing)
        // The page changes the text and hands it over at once, and its answer is held until it shows newer text.
        @discardableResult func run(_ script: String) async throws -> Any? {
            try await controller.webView.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page)
        }
        try await run(
            """
            const flush = window.editor.flush
            window.flushed = new Promise((flushed) => { window.markFlushed = flushed })
            window.editor.flush = (expected, sequence) => {
              window.editor.format('taskList', null, expected)
              const answer = flush(expected, sequence)
              window.markFlushed(true)
              return new Promise((answered) => { window.answerFlush = () => answered(answer) })
            }
            """)
        let handing = Task { await controller.handOver() }
        #expect(try await run("return await window.flushed") as? Bool == true)
        controller.show("Outside\n")
        #expect(await eventually { controller.showsText })

        try await run("window.answerFlush()")

        #expect(await handing.value == .text(HandedOverText(markdown: "- [ ] Milk\n", generation: typedOn)))
        #expect(reported.isEmpty, "The hand-over took the change, so the page did not report it too.")
    }

    /// Only an answer of nothing says the page has nothing to hand over.
    ///
    /// Any other answer the app cannot read may stand for typing, so the hand-over fails and the person is told.
    @Test(arguments: ["42", "'Milk'", "[1]", "{ markdown: 'Milk' }", "{ generation: 1 }"])
    func anAnswerThePageCannotReadFailsTheHandOver(answer: String) async throws {
        let folder = try #require(ItemEditor.pageFolder)
        let controller = EditorPageController(folder: folder, itemID: "item-1", flushLimit: .seconds(60))
        defer { controller.teardown() }
        controller.show("Milk\n")
        #expect(await settle(controller) == .nothing)
        _ = try await controller.webView.callAsyncJavaScript(
            "window.editor.flush = () => (\(answer))", arguments: [:], in: nil, contentWorld: .page)

        guard case .failed(let reason) = await controller.handOver() else {
            Issue.record("An answer the app cannot read is never taken for nothing to hand over.")
            return
        }
        #expect(reason == "The editor ran into a problem, so your most recent typing might not be saved.")
    }

    @Test(arguments: ["null", "undefined"])
    func anAnswerOfNothingHandsNothingOver(answer: String) async throws {
        let folder = try #require(ItemEditor.pageFolder)
        let controller = EditorPageController(folder: folder, itemID: "item-1", flushLimit: .seconds(60))
        defer { controller.teardown() }
        controller.show("Milk\n")
        #expect(await settle(controller) == .nothing)
        _ = try await controller.webView.callAsyncJavaScript(
            "window.editor.flush = () => (\(answer))", arguments: [:], in: nil, contentWorld: .page)

        #expect(await controller.handOver() == .nothing)
    }

    /// A page that loads again after its process ended shows the text it last handed over, so typing after that is
    /// saved on top of it and never over it.
    @Test func textHandedOverIsWhatThePageShowsWhenItLoadsAgain() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Milk\n"))
        let editor = session(document, rescue: scratch.rescue)
        let folder = try #require(ItemEditor.pageFolder)
        let controller = EditorPageController(folder: folder, itemID: "item-1", flushLimit: .seconds(60))
        defer { controller.teardown() }
        var reported: [String] = []
        controller.handlers.changed = {
            reported.append($0)
            editor.bodyEdited($0, generation: $1)
        }
        await editor.start()
        editor.attach(controller)
        #expect(await settle(controller) == .nothing)
        @discardableResult func run(_ script: String) async throws -> Any? {
            try await controller.webView.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page)
        }

        // The person makes the line a task just as a flush asks, so the hand-over takes it and the page never reports it.
        try await run(
            """
            const flush = window.editor.flush
            window.editor.flush = (expected, sequence) => {
              window.editor.format('taskList', null, expected)
              return flush(expected, sequence)
            }
            """)
        _ = await editor.flush(.body)
        #expect(sameBytes(document.current?.body, "- [ ] Milk\n"))
        #expect(reported.isEmpty)

        controller.processEnded()
        #expect(await eventually(timeout: .seconds(30)) { controller.showsText }, "The page loaded again.")
        #expect(await controller.handOver() == .nothing, "The page shows the text it handed over, and nothing more.")

        try await run("window.editor.format('orderedList')")
        _ = await editor.flush(.body)
        #expect(sameBytes(document.current?.body, "1. [ ] Milk\n"), "The change is saved on top of the task.")
        #expect(document.saves.count == 2)
        #expect(document.copies.isEmpty)
        #expect(editor.notices.isEmpty)
    }
}
