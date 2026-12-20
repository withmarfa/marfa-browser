import AppKit
import BrowserCore
import BrowserDesign
import Foundation
import SwiftUI
import TestSupport
import Testing
import WebKit

@testable import ItemEditor

/// The item's heading as the real page draws it, in a web view that is never shown: what the title's field tells the
/// app, byte for byte, and where the heading sits.
@Suite(.timeLimit(.minutes(3)))
@MainActor
struct EditorHeadingPageTests {
    /// A page that shows `title`, with what it tells the app of the title.
    @MainActor
    @Observable
    final class Page {
        @ObservationIgnored let controller: EditorPageController
        private(set) var titles: [String] = []

        init(
            title: String, body: String = "Some text\n", width: CGFloat = 900, height: CGFloat = 600,
            flushLimit: Duration = .seconds(30)
        ) throws {
            let folder = try #require(ItemEditor.pageFolder)
            controller = EditorPageController(folder: folder, itemID: "item-1", flushLimit: flushLimit)
            controller.webView.frame = NSRect(x: 0, y: 0, width: width, height: height)
            controller.handlers.titleChanged = { [weak self] in self?.titles.append($0) }
            controller.apply(EditorHeadingPageTests.heading())
            controller.setTitle(title)
            controller.show(body)
        }

        /// Waits until the page has drawn the heading and holds the text it was given.
        ///
        /// It asks the page for nothing, so a page made with a short `flushLimit` settles on a slow machine too.
        func settle() async {
            let place = controller.headingPlace
            await until { place.isDrawn && place.textIsShown }
        }

        @discardableResult
        func run(_ script: String, _ arguments: [String: Any] = [:]) async throws -> Any? {
            try await controller.webView.callAsyncJavaScript(
                script, arguments: arguments, in: nil, contentWorld: .page)
        }

        /// Changes the field as the person does: `text` goes in at `offset` of the field's own text.
        func type(_ text: String, at offset: Int, telling: Bool = true) async throws {
            try await run(
                """
                const field = document.querySelector('#heading textarea')
                field.setRangeText(text, offset, offset, 'end')
                if (telling) field.dispatchEvent(new InputEvent('input', { inputType: 'insertText', data: text }))
                """, ["text": text, "offset": offset, "telling": telling])
        }

        /// Makes the page hold each offered title, unrun and unanswered, until `answerOffers()` runs them in order.
        func holdOffers() async throws {
            try await run(
                """
                const show = window.editor.showTitle
                const offers = []
                const waiting = []
                window.offered = []
                window.whenOffered = (title) =>
                  window.offered.includes(title) ? Promise.resolve() : new Promise((done) => waiting.push([title, done]))
                window.editor.showTitle = (text, expected) => {
                  window.offered.push(text)
                  for (const [title, done] of waiting) if (title === text) done()
                  return new Promise((answer) => offers.push(() => answer(show(text, expected))))
                }
                window.answerOffers = () => {
                  window.editor.showTitle = show
                  for (const offer of offers) offer()
                }
                """)
        }

        /// Waits until `title` has been offered to the page since it began to hold offers, and says whether it was.
        ///
        /// A call into the page cannot be cancelled, so the page itself gives up after two minutes.
        func offered(_ title: String) async throws -> Bool {
            let script = """
                const gaveUp = new Promise((done) => setTimeout(() => done(false), 120000))
                return await Promise.race([window.whenOffered(title).then(() => true), gaveUp])
                """
            return try await run(script, ["title": title]) as? Bool == true
        }

        /// What the title's field holds, as the field gives it.
        func field() async throws -> String? {
            try await run("return document.querySelector('#heading textarea').value") as? String
        }

        func number(_ expression: String) async throws -> Double {
            try #require(try await run("return \(expression)") as? Double)
        }
    }

    static func heading(
        line: String? = "Edited today at 09:14", link: ItemHeadingLines.Link? = nil, topInset: Double = 32,
        textSize: CGFloat = TextStyle.baseSize
    ) -> EditorHeading {
        EditorHeading(
            placeholder: "Title", lines: ItemHeadingLines(line: line, link: link), topInset: topInset,
            checksSpelling: true, textSize: textSize)
    }

    // MARK: The title's bytes

    @Test func aTitleChangedInTheMiddleReachesTheAppChangedOnlyWhereThePersonTyped() async throws {
        // A CRLF and a CR, which a field gives back as LF, an "é" in two characters, and trailing spaces.
        let title = "One\r\ntwo\rCafe\u{301}  "
        let page = try Page(title: title)
        defer { page.controller.teardown() }
        await page.settle()
        let shown = try #require(try await page.field())
        #expect(sameBytes(shown, "One\ntwo\nCafe\u{301}  "), "WebKit's field gives line endings back as LF.")

        try await page.type("X", at: 5)

        await until { page.titles.count == 1 }
        let told = try #require(page.titles.first)
        #expect(
            told.utf8.elementsEqual("One\r\ntXwo\rCafe\u{301}  ".utf8),
            "Only the X is new: \(told.debugDescription)")
        #expect(await page.controller.handOverTitle() == .text(told))
    }

    @Test func aTitleShownAndLeftAlonePostsNothingAndHandsNothingOver() async throws {
        let page = try Page(title: "One\r\ntwo\rCafe\u{301}  ")
        defer { page.controller.teardown() }
        await page.settle()

        try await page.run(
            """
            const field = document.querySelector('#heading textarea')
            field.focus()
            field.dispatchEvent(new InputEvent('input'))
            field.blur()
            """)

        #expect(await page.controller.handOverTitle() == .nothing)
        #expect(page.titles.isEmpty)
    }

    // MARK: A title from the app

    @Test func typingStillOnItsWayReachesTheAppBeforeTheAnswerToAnOffer() async throws {
        let page = try Page(title: "Old")
        defer { page.controller.teardown() }
        await page.settle()
        // The person typed, and the page has not told the app yet.
        try await page.type(" typed", at: 3, telling: false)

        let answer = await page.controller.offerTitle("From elsewhere", replacing: "Old")

        #expect(answer == .typed)
        #expect(page.titles == ["Old typed"], "The typing reached the app before the answer did.")
        let field = try await page.field()
        #expect(field == "Old typed")
    }

    @Test func anOfferedTitleShowsWhileTheFieldHoldsTheTitleTheAppHas() async throws {
        let page = try Page(title: "Old")
        defer { page.controller.teardown() }
        await page.settle()

        #expect(await page.controller.offerTitle("From elsewhere", replacing: "Old") == .shown)

        let field = try await page.field()
        #expect(field == "From elsewhere")
        #expect(page.titles.isEmpty)
        #expect(await page.controller.handOverTitle() == .nothing)
    }

    @Test func aTitleTypedAndNotYetToldIsHandedOver() async throws {
        let page = try Page(title: "Old")
        defer { page.controller.teardown() }
        await page.settle()
        try await page.type("!", at: 3, telling: false)

        #expect(await page.controller.handOverTitle() == .text("Old!"))
    }

    @Test func anOfferThePageCannotAnswerShowsNothingTheSessionDoesNotHold() async throws {
        let page = try Page(title: "Old")
        defer { page.controller.teardown() }
        await page.settle()
        try await page.run("window.editor.showTitle = () => { throw new Error('The page broke.') }")

        #expect(await page.controller.offerTitle("From elsewhere", replacing: "Old") == .unanswered)

        // The page loads again, and shows the title the session holds, not the one it was offered.
        try await page.run("window.loadedBefore = true")
        page.controller.webView.reload()
        let shown = """
            const field = document.querySelector('#heading textarea')
            return window.loadedBefore || !window.editor || !field || field.disabled ? null : field.value
            """
        var title: String?
        _ = await eventuallyAsking(timeout: .seconds(30)) {
            title = try? await page.run(shown) as? String
            return title != nil
        }
        #expect(title == "Old")
        #expect(await page.controller.offerTitle("From elsewhere", replacing: "Old") == .shown)
        #expect(try await page.field() == "From elsewhere")
    }

    /// A page that takes an offered title but never answers holds the session's queue only for the page's time limit.
    ///
    /// So a save still goes out. A title the page took after the session stopped waiting is the session's once the
    /// page answers again.
    @Test func aPageThatNeverAnswersAnOfferedTitleHoldsNoSaveBack() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan", body: "Some text\n"))
        let editor = session(document, rescue: scratch.rescue)
        let page = try Page(title: "Plan", flushLimit: .milliseconds(300))
        let controller = page.controller
        defer { controller.teardown() }
        controller.handlers.changed = { editor.bodyEdited($0, generation: $1) }
        controller.handlers.titleChanged = { editor.titleEdited($0) }
        await editor.start()
        editor.attach(controller)
        await page.settle()
        try await page.holdOffers()

        document.change(title: "Theirs")
        await until { editor.running == .update }
        editor.bodyEdited("Mine\n")
        await editor.save()

        #expect(document.saves.map(\.edit.body) == ["Mine\n"], "The save went out though the page never answered.")
        #expect(editor.title == "Plan", "The session holds no title the page has not said it shows.")

        try await page.run("window.answerOffers()")

        await until { sameBytes(editor.title, "Theirs") }
        #expect(try await page.field() == "Theirs")
        #expect(editor.notices.isEmpty)
        editor.titleEdited("Theirs, then mine")
        await editor.save()
        #expect(sameBytes(document.current?.title, "Theirs, then mine"))
        #expect(document.copies.isEmpty)
        #expect(editor.notices.isEmpty, "The title was saved on the version that holds the title the page showed.")
    }

    /// A title the page took after the session stopped waiting is replaced by a newer one offered after it.
    ///
    /// The page runs the offers in the order they were made: the late one puts its title in the field without the
    /// session knowing, and the newer one, offered in place of the session's title, then finds the field holding the
    /// late title. Nothing the person typed is in the field, so it takes the newer title.
    @Test func aLateOfferFollowedByANewerOneShowsTheNewerTitle() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan", body: "Some text\n"))
        let editor = session(document, rescue: scratch.rescue)
        let page = try Page(title: "Plan", flushLimit: .milliseconds(300))
        let controller = page.controller
        defer { controller.teardown() }
        controller.handlers.changed = { editor.bodyEdited($0, generation: $1) }
        controller.handlers.titleChanged = { editor.titleEdited($0) }
        await editor.start()
        editor.attach(controller)
        await page.settle()
        try await page.holdOffers()

        document.change(title: "Theirs")
        #expect(try await page.offered("Theirs"))
        await until { editor.running == nil }
        document.change(title: "Newer")
        #expect(try await page.offered("Newer"))
        #expect(editor.title == "Plan", "The session holds no title the page has not said it shows.")

        try await page.run("window.answerOffers()")

        await until { sameBytes(editor.title, "Newer") }
        #expect(try await page.field() == "Newer", "The field shows the newer title, not the late one.")
        #expect(editor.notices.isEmpty)
        try await page.type(", then mine", at: 5)
        await until { sameBytes(editor.title, "Newer, then mine") }
        await editor.save()
        #expect(document.saves == [.init(edit: DocumentEdit(title: "Newer, then mine"), readAt: 3)])
        #expect(sameBytes(document.current?.title, "Newer, then mine"))
        #expect(document.copies.isEmpty)
    }

    /// Typing over a title the page took after the session stopped waiting is never replaced by a newer offer.
    @Test func typingOverALateOfferIsNeverReplaced() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan", body: "Some text\n"))
        let editor = session(document, rescue: scratch.rescue)
        let page = try Page(title: "Plan", flushLimit: .milliseconds(300))
        let controller = page.controller
        defer { controller.teardown() }
        controller.handlers.changed = { editor.bodyEdited($0, generation: $1) }
        controller.handlers.titleChanged = { editor.titleEdited($0) }
        await editor.start()
        editor.attach(controller)
        await page.settle()
        try await page.holdOffers()

        document.change(title: "Theirs")
        #expect(try await page.offered("Theirs"))
        await until { editor.running == nil }
        // The late offer reaches the field, and the person types over it before the page tells the session.
        try await page.run(
            """
            window.answerOffers()
            const field = document.querySelector('#heading textarea')
            field.setRangeText(' mine', 6, 6, 'end')
            """)
        document.change(title: "Newer")

        await until { sameBytes(editor.title, "Theirs mine") }
        #expect(try await page.field() == "Theirs mine", "The field keeps what the person typed.")
        await until { editor.notices.map(\.kind) == [.changedElsewhere] }
        await editor.save()
        // The session never heard that the field showed "Theirs", so the Marfa decides between the two.
        #expect(document.saves == [.init(edit: DocumentEdit(title: "Theirs mine"), readAt: 1)])
    }

    @Test func aPageStillLoadingForTheFirstTimeHasNoTitleToHandOver() async throws {
        // A folder with no page in it, so the page never loads.
        let empty = FileManager.default.temporaryDirectory.appending(path: "ItemEditorTests \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: empty) }
        let controller = EditorPageController(folder: empty, itemID: "item-1", flushLimit: .milliseconds(200))
        defer { controller.teardown() }
        controller.setTitle("Plan")

        #expect(await controller.handOverTitle() == .nothing, "Nothing could have been typed in a page not shown.")
    }

    @Test func aPageLoadingAgainAfterItEndedStillFailsToHandItsTitleOver() async throws {
        let folder = try #require(ItemEditor.pageFolder)
        let controller = EditorPageController(folder: folder, itemID: "item-1", flushLimit: .milliseconds(20))
        defer { controller.teardown() }
        controller.apply(Self.heading())
        controller.setTitle("Plan")
        controller.show("Some text\n")
        await until { controller.headingPlace.isDrawn }

        controller.processEnded()

        guard case .failed = await controller.handOverTitle() else {
            Issue.record("The page may have held typing when it ended, so the hand-over fails.")
            return
        }
    }

    /// InkKit rings the whole text once a key has moved the keyboard there, as Return in the title does.
    ///
    /// Only a real key press puts the page in that state, and none can be made off screen, so this holds what
    /// decides the ring: the rule InkKit draws it with still reads the token, the token is zero where the text is, and
    /// the title's own rule draws none.
    @Test func neitherTheTextNorTheTitleIsRingedWhenAKeyMovesTheKeyboardThere() async throws {
        let page = try Page(title: "Title")
        defer { page.controller.teardown() }
        await page.settle()
        let script = """
            const rules = [...document.styleSheets].flatMap((sheet) => [...sheet.cssRules])
            const styled = (selector) => rules.filter((rule) => rule.selectorText?.includes(selector))
            const surface = styled('.ProseMirror:focus-visible')
            const title = styled('#heading textarea:focus-visible')
            const text = document.querySelector('#editor [contenteditable]')
            return [
              surface.length > 0 && surface.every((rule) => rule.cssText.includes('outline: var(--inkkit-surface-focus-width')),
              getComputedStyle(text).getPropertyValue('--inkkit-surface-focus-width').trim(),
              title.length > 0 && title.every((rule) => rule.style.outlineStyle === 'none'),
            ].join(' ')
            """

        let rings = try await page.run(script) as? String

        #expect(rings == "true 0px true", "The caret shows where the keyboard is, as in a native text view.")
    }

    // MARK: The keyboard

    @Test func returnInTheTitleMovesToTheText() async throws {
        let page = try Page(title: "Title")
        defer { page.controller.teardown() }
        await page.settle()

        let placeScript = """
            const field = document.querySelector('#heading textarea')
            field.focus()
            const event = new KeyboardEvent('keydown', { key: 'Enter', cancelable: true, bubbles: true })
            field.dispatchEvent(event)
            const active = document.activeElement
            return [event.defaultPrevented, !!active && !!active.closest('#editor'), field.value].join(' ')
            """
        let place = try await page.run(placeScript) as? String

        #expect(place == "true true Title")
        #expect(page.titles.isEmpty)
    }

    @Test func theTitleTakesTheKeyboardWithTheCaretWhereTheAppSays() async throws {
        let page = try Page(title: "Lisbon in May")
        defer { page.controller.teardown() }
        await page.settle()

        page.controller.takeKeyboardInTitle(at: 7..<9)

        let controller = page.controller
        #expect(await controller.handOverTitle() == .nothing)
        let caretScript = """
            const field = document.querySelector('#heading textarea')
            return [document.activeElement === field, field.selectionStart, field.selectionEnd].join(' ')
            """
        let caret = try await page.run(caretScript) as? String
        #expect(caret == "true 7 9")
    }

    // MARK: Where the heading sits

    @Test(arguments: [EditorPageWidth.narrow, .standard, .wide], [CGFloat(1_200), 520])
    func theTitleStartsWhereTheTextDoes(width: EditorPageWidth, window: CGFloat) async throws {
        let page = try Page(title: "Lisbon in May: what we decided", width: window)
        defer { page.controller.teardown() }
        var settings = EditorTextSettings(try untouchedPreferences())
        settings.pageWidth = Double(width.column.rawValue)
        page.controller.apply(settings)
        await page.settle()

        let title = try await page.number("document.querySelector('#heading textarea').getBoundingClientRect().left")
        let text = try await page.number("document.querySelector('#editor p').getBoundingClientRect().left")
        let end = try await page.number("document.querySelector('#heading textarea').getBoundingClientRect().right")

        #expect(abs(title - text) < 0.5, "The title starts at \(title) and the text at \(text).")
        let column = Double(width.column.rawValue)
        let margin = Double(Spacing.pageMargin)
        #expect(abs(title - max(margin, (Double(window) - column) / 2)) < 0.5)
        #expect(abs((end - title) - min(column, Double(window) - 2 * margin)) < 0.5)
    }

    @Test func theHeadingIsDrawnFromTheDesignsTokens() async throws {
        let link = ItemHeadingLines.Link(
            url: try #require(URL(string: "https://carris.pt/en/tram-28")), shown: "carris.pt/en/tram-28")
        let page = try Page(title: "Tram 28")
        defer { page.controller.teardown() }
        page.controller.apply(Self.heading(line: "Saved yesterday at 18:52", link: link))
        await page.settle()

        func style(_ selector: String, _ property: String) async throws -> String? {
            try await page.run(
                "return getComputedStyle(document.querySelector(selector))[property]",
                ["selector": selector, "property": property]) as? String
        }
        #expect(try await style("#heading textarea", "fontSize") == "\(Int(TextStyle.largeTitle.pointSize))px")
        #expect(try await style("#heading textarea", "lineHeight") == "\(Int(TextStyle.largeTitle.linePoints))px")
        #expect(try await style("#heading textarea", "fontWeight") == "700")
        #expect(try await style("#heading .heading-line", "fontSize") == "\(Int(TextStyle.callout.pointSize))px")
        // Each part's gap is the design's, less the room CSS puts above its words (its lead).
        func gap(_ part: String) async throws -> Double {
            try await page.number(
                """
                (() => {
                  const style = getComputedStyle(document.querySelector('#heading .heading-\(part)'))
                  return parseFloat(style.marginTop)
                    + parseFloat(getComputedStyle(document.querySelector('#heading')).getPropertyValue('--heading-\(part)-lead'))
                })()
                """)
        }
        #expect(abs(try await gap("line") - Double(Spacing.step6)) < 0.02)
        #expect(abs(try await gap("link") - Double(Spacing.step16)) < 0.02)
        #expect(try await style("#heading", "paddingTop") == "\(Int(PageTop.item.inset))px")
        let top = try await page.number("document.querySelector('#heading textarea').getBoundingClientRect().top")
        let lead = try await page.number(
            "-parseFloat(getComputedStyle(document.querySelector('#heading textarea')).marginTop)")
        // WebKit lays out in 1/64 of a point.
        #expect(abs(top + lead - Double(PageTop.item.inset)) < 0.02, "The title's first line starts at the top inset.")
        #expect(lead > 0 && lead < 1, "Only the half of the line's room CSS puts above it, \(lead), is taken back.")
        let wordsScript = """
            const heading = document.querySelector('#heading')
            return [
              heading.querySelector('textarea').placeholder,
              heading.querySelector('.heading-line').textContent,
              heading.querySelector('.heading-address').textContent,
              heading.querySelector('.heading-link').href,
              getComputedStyle(heading.querySelector('.heading-icon')).maskImage.startsWith('url("data:image/png'),
            ].join('|')
            """
        let words = try await page.run(wordsScript) as? String
        #expect(words == "Title|Saved yesterday at 18:52|carris.pt/en/tram-28|https://carris.pt/en/tram-28|true")
    }

    /// At a larger interface text size the line and the link grow as the formatting bar does, and the title, the
    /// item's own words, keeps its size as the text does.
    @Test func theLineAndTheLinkFollowTheInterfacesTextSize() async throws {
        let link = ItemHeadingLines.Link(
            url: try #require(URL(string: "https://carris.pt/en/tram-28")), shown: "carris.pt/en/tram-28")
        let page = try Page(title: "Tram 28")
        defer { page.controller.teardown() }
        page.controller.apply(Self.heading(line: "Saved yesterday at 18:52", link: link, textSize: 24))
        await page.settle()

        func size(_ selector: String) async throws -> String? {
            try await page.run(
                "return getComputedStyle(document.querySelector(selector)).fontSize", ["selector": selector]) as? String
        }
        #expect(try await size("#heading textarea") == "\(Int(TextStyle.largeTitle.pointSize))px")
        #expect(try await size("#heading .heading-line") == "\(Int(TextStyle.callout.pointSize(textSize: 24)))px")
        #expect(try await size("#heading .heading-address") == "\(Int(TextStyle.body.pointSize(textSize: 24)))px")
    }

    // MARK: Scrolling

    @Test func aTitleScrolledOutOfViewIsToldToTheApp() async throws {
        let body = EditorPageTests.markdown(characters: 20_000)
        let page = try Page(title: "Lisbon in May", body: body)
        defer { page.controller.teardown() }
        // A page draws, and says what it sees, only in a window. This one is never shown.
        let window = NSWindow(
            contentRect: page.controller.webView.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = page.controller.webView
        await page.settle()
        let place = page.controller.headingPlace
        /// Waits for `reached`, drawing the page meanwhile: a page in a window not on screen says what it sees only
        /// as it is drawn.
        func drawing(until reached: @MainActor () -> Bool) async -> Bool {
            await eventuallyAsking {
                _ = try? await page.controller.webView.takeSnapshot(configuration: nil)
                return reached()
            }
        }
        // The page's own observer of the title is told of what it sees in the same drawing as one made here, and
        // before it, so once this one has been told, the page has said what it saw.
        try await page.run(
            """
            window.observed = false
            new IntersectionObserver(() => { window.observed = true })
              .observe(document.querySelector('#heading textarea'))
            """)
        #expect(
            await eventuallyAsking {
                _ = try? await page.controller.webView.takeSnapshot(configuration: nil)
                return (try? await page.run("return window.observed") as? Bool) == true
            })
        #expect(place.titleIsVisible, "A heading the page has only just drawn is not a title scrolled away.")

        try await page.run("window.scrollTo(0, 2000)")
        let moved = try await page.number("document.querySelector('#heading textarea').getBoundingClientRect().bottom")
        #expect(moved < 0, "The title moved up out of the page with the text.")
        #expect(await drawing { !place.titleIsVisible })

        try await page.run("window.scrollTo(0, 0)")
        #expect(await drawing { place.titleIsVisible })
    }

    @Test func theOutlineIsThePagesOwnAndGoesToTheHeadingItNamesWhichIsThenInView() async throws {
        let filler = EditorPageTests.markdown(characters: 6_000, structured: false)
        // The last two headings are too near the end of the text to reach the top of the view.
        let body = [
            "> ## Quoted", filler, "Setext\n======", filler, "## Days", filler,
            "## Days", "Short.", "## End", "The end.",
        ].joined(separator: "\n\n")
        let page = try Page(title: "Lisbon in May", body: body)
        defer { page.controller.teardown() }
        let window = NSWindow(
            contentRect: page.controller.webView.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = page.controller.webView
        let outline = page.controller.outline
        // A line scanner sees neither the quoted heading nor the setext one.
        await until { outline.headings != nil }
        #expect(
            outline.headings == [
                MarkdownHeading(level: 2, text: "Quoted"), MarkdownHeading(level: 1, text: "Setext"),
                MarkdownHeading(level: 2, text: "Days"), MarkdownHeading(level: 2, text: "Days"),
                MarkdownHeading(level: 2, text: "End"),
            ])

        let marks = { (heading: Int) in
            await eventuallyAsking {
                _ = try? await page.controller.webView.takeSnapshot(configuration: nil)
                return outline.current == heading
            }
        }
        let top = { (heading: Int) in
            try await page.number(
                "document.querySelectorAll('.ProseMirror h2')[\(heading)].getBoundingClientRect().top")
        }

        // Of two headings that read the same, the place names one, and it is the one in view though it is not at the
        // top and another is drawn below it.
        page.controller.goToHeading(at: 3, text: "Days")
        #expect(await marks(3))
        #expect(try await top(2) < page.number("innerHeight"), "The page went to the second Days.")

        page.controller.goToHeading(at: 2, text: "Days")
        #expect(await marks(2))
        let first = try await top(1)
        #expect((-1..<150).contains(first), "The heading went to the top of the view, not \(first) from it.")

        // Scrolled to the end, the last heading drawn is the one in view.
        try await page.run("window.scrollTo(0, document.documentElement.scrollHeight)")
        #expect(await marks(4))

        page.controller.lock()
        #expect(outline.headings == nil, "A page that takes no input offers no heading to go to.")
    }
}

/// The page's heading against the design's own `ItemHeading`, which stands in for it while the page loads and which a
/// new item's page shows before the item is added: the words are drawn in the same place, so nothing jumps when one
/// gives way to the other.
///
/// With the Mac's scroll bars always shown, as with a mouse, the page's scroll bar takes its width from the page, and
/// the app's heading has none beside it. AppKit reads that setting once for each process, so a test cannot turn it on:
/// these take the same room from the page as such a bar does (`scrollBarRoom`) while the web view keeps its width. A Mac
/// set so, such as CI's runner, also draws a real bar beside the page here, since the text is longer than the page.
@Suite(.timeLimit(.minutes(3)))
@MainActor
struct EditorHeadingPlaceTests {
    private static let size = CGSize(width: 900, height: 220)
    private static let title = "Lisbon in May: what we decided"
    private static let line = "Edited today at 09:14"
    /// The room WebKit's scroll bar takes from the page when the Mac shows scroll bars always.
    private static let scrollBarRoom = 17
    /// Text longer than the page, so the page scrolls.
    private static let body = String(
        repeating: "A paragraph of the item's text, long enough to scroll the page.\n\n", count: 30)

    /// The boxes of the ink in a picture, in points from its top left: the title's line, then the line under it.
    ///
    /// It reads the picture's bytes, not a color for each pixel, which takes long enough to hold up the other tests on
    /// the main actor.
    private func ink(in bitmap: NSBitmapImageRep, points: CGSize) throws -> [CGRect] {
        let image = try #require(bitmap.cgImage)
        let width = image.width
        let height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try #require(
                CGContext(
                    data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        let scale = CGFloat(width) / points.width
        var rows: [(top: Int, bottom: Int, left: Int, right: Int)] = []
        var open: (top: Int, bottom: Int, left: Int, right: Int)?
        for y in 0..<height {
            var left = Int.max
            var right = -1
            // More than half opaque.
            for x in 0..<width where pixels[(y * width + x) * 4 + 3] > 127 {
                left = min(left, x)
                right = max(right, x)
            }
            if right >= 0 {
                open = open.map { ($0.top, y, min($0.left, left), max($0.right, right)) } ?? (y, y, left, right)
            } else if let row = open {
                rows.append(row)
                open = nil
            }
        }
        if let open { rows.append(open) }
        return rows.map {
            CGRect(
                x: CGFloat($0.left) / scale, y: CGFloat($0.top) / scale,
                width: CGFloat($0.right - $0.left + 1) / scale, height: CGFloat($0.bottom - $0.top + 1) / scale)
        }
    }

    private func native() throws -> [CGRect] {
        let view = PageColumn(.reading) {
            ItemHeading(Text(verbatim: Self.title), line: Text(verbatim: Self.line))
        }
        .padding(.top, PageTop.item.inset)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        let bitmap = try OffscreenHost(view, in: .light, size: Self.size).bitmap()
        return try ink(in: bitmap, points: Self.size)
    }

    /// Takes from the page's width the room a scroll bar always shown takes, keeping the web view's own.
    private static func takeScrollBarRoom(_ page: EditorHeadingPageTests.Page) async throws {
        try await page.run(
            "document.documentElement.style.marginRight = room + 'px'", ["room": Self.scrollBarRoom])
    }

    /// The ink of the page's heading, with the room a scroll bar takes or without.
    private func page(besideAScrollBar: Bool) async throws -> [CGRect] {
        let page = try EditorHeadingPageTests.Page(
            title: Self.title, body: Self.body, width: Self.size.width, height: Self.size.height)
        defer { page.controller.teardown() }
        page.controller.webView.appearance = NSAppearance(named: .aqua)
        // The Editor settings at their defaults, so the column is the reading width.
        page.controller.apply(EditorTextSettings(try untouchedPreferences()))
        page.controller.apply(EditorHeadingPageTests.heading(line: Self.line))
        await page.settle()
        if besideAScrollBar { try await Self.takeScrollBarRoom(page) }
        let picture = try await page.controller.webView.takeSnapshot(configuration: nil)
        let bitmap = try #require(
            picture.cgImage(forProposedRect: nil, context: nil, hints: nil).map(NSBitmapImageRep.init(cgImage:)))
        return try ink(in: bitmap, points: Self.size)
    }

    @Test(arguments: [false, true])
    func thePageDrawsTheHeadingWhereTheDesignsHeadingIsDrawn(besideAScrollBar: Bool) async throws {
        let native = try native()
        let page = try await page(besideAScrollBar: besideAScrollBar)
        try #require(native.count >= 2 && page.count >= 2, "Each draws a title and a line: \(native) \(page)")
        for (name, index) in [("title", 0), ("line", 1)] {
            let a = native[index]
            let b = page[index]
            let words = besideAScrollBar ? "Beside a scroll bar, the \(name)" : "The \(name)"
            #expect(abs(a.minX - b.minX) <= 1, "\(words) starts at \(a.minX) natively and \(b.minX) in the page.")
            #expect(abs(a.minY - b.minY) <= 1, "\(words)'s top is \(a.minY) natively and \(b.minY) in the page.")
            #expect(abs(a.maxY - b.maxY) <= 1, "\(words)'s foot is \(a.maxY) natively and \(b.maxY) in the page.")
            #expect(abs(a.maxX - b.maxX) <= 2, "\(words) ends at \(a.maxX) natively and \(b.maxX) in the page.")
        }
    }

    /// Beside a scroll bar, the text keeps the title's column: it starts and ends where the title does.
    @Test func theTextKeepsTheTitlesColumnBesideAScrollBar() async throws {
        let page = try EditorHeadingPageTests.Page(title: Self.title, body: Self.body, width: 900, height: 300)
        defer { page.controller.teardown() }
        page.controller.apply(EditorTextSettings(try untouchedPreferences()))
        await page.settle()
        try await Self.takeScrollBarRoom(page)

        @MainActor func box(_ selector: String) async throws -> [Double] {
            let script = """
                const r = document.querySelector(selector).getBoundingClientRect()
                return [r.left, r.right]
                """
            let box = try await page.run(script, ["selector": selector]) as? [Double]
            return try #require(box)
        }
        let title = try await box("#heading textarea")
        let text = try await box("#editor p")
        let column = Double(PageWidth.reading.rawValue)
        #expect(abs(title[0] - (900 - column) / 2) < 0.5, "The title starts at \(title[0]).")
        #expect(abs(title[1] - title[0] - column) < 0.5, "The title's column is \(title[1] - title[0]) wide.")
        #expect(abs(text[0] - title[0]) < 0.5, "The text starts at \(text[0]) and the title at \(title[0]).")
        #expect(abs(text[1] - title[1]) < 0.5, "The text ends at \(text[1]) and the title at \(title[1]).")
    }
}

/// Draws the item's page as the real editor page draws it, heading and text, at rest and scrolled, to pictures.
///
/// It runs only when `ITEM_EDITOR_RENDER_DIR` names a folder to write to, as `FormattingBarRenderTests` does. Each
/// picture is the web view alone on the sheet's color: the item's bar above it is the shell's, and is drawn by
/// `ItemBarGallery` in `BrowserDesign`.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["ITEM_EDITOR_RENDER_DIR"] != nil), .timeLimit(.minutes(3)))
@MainActor struct EditorHeadingRenderTests {
    private static let body = """
        Four nights in Lisbon, 14 to 18 May. Inês and Tom join us for the weekend, and we keep two days free.

        ## Getting there

        The morning flight lands before noon. Take the metro to Baixa-Chiado, then walk up to the flat in Alfama.

        - Passports and the adaptor
        - The good camera
        - Walking shoes

        ## What we decided

        Tram 28 on the first afternoon, Belém on the second day, and Sintra by train if the weather holds. Dinner is \
        booked for Saturday at eight.

        ## Still open

        Whether to hire a car for the coast, and who brings the guidebook. Tom thinks the train is enough, and he is \
        probably right.

        ## Notes

        The flat has a washing machine. The market closes at two on Sunday. The viewpoint is best an hour before dusk.
        """

    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua], [CGFloat(1_000), 560])
    func drawsTheItemsPage(appearance: NSAppearance.Name, width: CGFloat) async throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["ITEM_EDITOR_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let size = CGSize(width: width, height: 520)
        let page = try EditorHeadingPageTests.Page(
            title: "Lisbon in May: what we decided", body: Self.body, width: size.width, height: size.height)
        defer { page.controller.teardown() }
        let web = page.controller.webView
        web.appearance = NSAppearance(named: appearance)
        let window = NSWindow(contentRect: web.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = web
        page.controller.apply(EditorTextSettings(try untouchedPreferences()))
        await page.settle()
        let name = "ItemPage-\(appearance == .darkAqua ? "dark" : "light")-\(width < 800 ? "narrow" : "default")"

        try await write(web, as: "\(name)-at-rest", in: folder, appearance: appearance)
        try await page.run("window.scrollTo(0, 200)")
        try await write(web, as: "\(name)-scrolled", in: folder, appearance: appearance)
    }

    private func write(
        _ web: WKWebView, as name: String, in folder: URL, appearance: NSAppearance.Name
    ) async throws {
        let picture = try await web.takeSnapshot(configuration: nil)
        let size = picture.size
        let drawn = NSImage(size: size, flipped: false) { rect in
            NSAppearance(named: appearance)?.performAsCurrentDrawingAppearance {
                NSColor(DesignColor.sheet).setFill()
                rect.fill()
            }
            picture.draw(in: rect)
            return true
        }
        let bitmap = try #require(drawn.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        try #require(bitmap.representation(using: .png, properties: [:]))
            .write(to: folder.appending(path: "\(name).png"))
    }
}
