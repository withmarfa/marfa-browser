import AppKit
import BrowserCore
import Observation
import WebKit
import os

/// What the formatting bar reads of the page.
@MainActor
@Observable
final class EditorCaret {
    var state = CaretState()
}

/// What the find bar reads of the page: what find last found, while find is open.
@MainActor
@Observable
final class EditorFound {
    var text: FoundText?
}

/// What the page asks the app to do, which the editor model answers.
struct EditorPageHandlers {
    /// The page reports the body, with the number of the showing it was typed into.
    var changed: @MainActor (_ markdown: String, _ generation: Int) -> Void = { _, _ in }
    /// The person changed the title in the page's field.
    var titleChanged: @MainActor (_ title: String) -> Void = { _ in }
    var hiddenText: @MainActor (_ text: String) -> Void = { _ in }
    var filesLeftOut: @MainActor (EditorPictures.LeftOut) -> Void = { _ in }
    var picturesNotPlaced: @MainActor ([PlacedPicture]) -> Void = { _ in }
    var failed: @MainActor (_ message: String) -> Void = { _ in }
    var pageLost: @MainActor () -> Void = {}
    var openItemLink: @MainActor (_ item: String, _ link: PageLink) -> Void = { _, _ in }
    var request: @MainActor (_ request: ItemRequest) async -> Any? = { _ in nil }
}

/// Hosts the editor page in a web view and speaks to it.
///
/// The page is a fixed, bundled file: it loads nothing else and follows no link. It reports each change as it is made, so
/// the app holds the text, and it hands over anything not yet reported when asked.
@MainActor
public final class EditorPageController: NSObject, EditorPageDriving, HeadingNavigating {
    let webView: EditorWebKitView
    let caret = EditorCaret()
    let found = EditorFound()
    let headingPlace = EditorHeadingPlace()
    /// Whether the title's field holds the keyboard, which has an undo of its own in the page.
    private(set) var titleHoldsKeyboard = false
    public let outline = PageOutline()
    var handlers = EditorPageHandlers()

    private let pageURL: URL
    private let folder: URL
    static let usualFlushLimit: Duration = .seconds(5)
    private let flushLimit: Duration
    /// How long a failed hand-over stands for the page's other field.
    private let failureMemory: Duration
    public let itemID: String
    private var isReady = false
    private(set) var generation = 0
    private var hasText = false
    /// Whether the text has gone to the page as it loaded this time.
    private var loadedOnce = false
    /// Whether the page has taken in a text as it loaded this time.
    private(set) var textIsShown: Bool {
        get { headingPlace.textIsShown }
        set { headingPlace.textIsShown = newValue }
    }
    /// Whether the page has taken in a text, in this load or one before it.
    private(set) var hasShownText = false
    /// The body's text of each recent showing, as the page last told the app of it.
    private(set) var pageText = PageText()
    private var settings: EditorTextSettings?
    private var heading: EditorHeading?
    /// The title the page shows, or will show once it is ready: as the session gave it, then as the person changed it.
    private var title: String?
    /// Where the title takes the keyboard once the page shows it.
    private var titleCaret: Range<Int>?
    /// Whether the page has drawn a title since it loaded.
    private var titleIsShown = false
    /// Whether the page has ever drawn a title, in this load or one before it.
    private var hasShownATitle = false
    /// When the page last failed to hand its text over, and why.
    private var lastFailure: (reason: String, at: ContinuousClock.Instant, function: EditorPageFunction)?
    private var watchers: [Task<Void, Never>] = []
    /// The words find is open with, or `nil` while it is closed.
    private var findQuery: String?
    /// The finds waiting for the one the page is running.
    private var waitingFinds: [(query: String, direction: String?)] = []
    private var findIsRunning = false
    /// The height of the app's controls over the top of the page, such as the find bar.
    private var topInset: Double = 0
    /// Told of each function just before the page is called with it, so a test sees what the app calls.
    var onPageCall: ((EditorPageFunction) -> Void)?

    /// Refusals of a flush that pass once the page is done composing or importing.
    private static let passingRefusals: Set<String> = [
        "composition", "operation-pending", "stale-document", "hidden-text",
    ]

    /// - Parameters:
    ///   - folder: The editor page's folder, which holds `index.html`.
    ///   - flushLimit: How long the page has to hand its text over or to answer an offered title.
    ///   - failureMemory: How long a failed hand-over stands for the page's other field.
    ///   - picture: The picture an embed of a reference in the text names, which the page shows.
    init(
        folder: URL, itemID: String, flushLimit: Duration = usualFlushLimit, failureMemory: Duration = .seconds(1),
        picture: @escaping @MainActor (String) async -> PictureBytes? = { _ in nil }
    ) {
        self.folder = folder
        self.pageURL = folder.appending(path: "index.html")
        self.itemID = itemID
        self.flushLimit = flushLimit
        self.failureMemory = failureMemory
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(PictureSchemeHandler(picture: picture), forURLScheme: EditorPictures.scheme)
        webView = EditorWebKitView(frame: .zero, configuration: configuration)
        super.init()
        webView.history = { [weak self] in self?.typingHistory }
        // The script handlers hold the router until `teardown()` removes them.
        let router = Router(controller: self)
        configuration.userContentController.add(router, name: "host")
        configuration.userContentController.addScriptMessageHandler(router, contentWorld: .page, name: "items")
        webView.navigationDelegate = router
        webView.uiDelegate = router
        showSheetThrough()
        keepTypedWordsAsTyped()
        loadPage()
        watchers.append(
            Task { [weak self] in
                let center = NotificationCenter.default
                for await note in center.notifications(named: NSWindow.didBecomeKeyNotification) {
                    guard let self else { return }
                    if note.object as? NSWindow === self.webView.window { self.setHostActive(true) }
                }
            })
        watchers.append(
            Task { [weak self] in
                let center = NotificationCenter.default
                for await note in center.notifications(named: NSWindow.didResignKeyNotification) {
                    guard let self else { return }
                    if note.object as? NSWindow === self.webView.window { self.setHostActive(false) }
                }
            })
    }

    private func loadPage() {
        webView.loadFileURL(pageURL, allowingReadAccessTo: folder)
    }

    /// Lets the web view go: removes its handlers, which would keep this controller alive.
    func teardown() {
        for watcher in watchers { watcher.cancel() }
        watchers = []
        let content = webView.configuration.userContentController
        content.removeScriptMessageHandler(forName: "host")
        content.removeScriptMessageHandler(forName: "items", contentWorld: .page)
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.stopLoading()
    }

    /// Stops the person changing the page, while the editor saves its text before it goes.
    ///
    /// The page still hands over what it holds.
    func lock() {
        webView.lock()
        forgetOutline()
    }

    /// Stops the panel's outline offering headings to go to, as the page takes no input or has gone.
    private func forgetOutline() {
        outline.headings = nil
        outline.current = nil
    }

    /// Whether the page is ready and the person may still change it.
    private var takesInput: Bool { isReady && !webView.locked }

    /// Whether the page has loaded and taken in the text.
    var showsText: Bool { isReady && textIsShown }

    /// Whether pictures dropped now could go in the text: not in Markdown source, which shows the text as it is.
    var takesPictures: Bool { takesInput && textIsShown && !caret.state.sourceMode }

    /// Puts pictures attached to the item into the text at `point` in the web view, and says whether they went in.
    func insertPictures(_ pictures: [PlacedPicture], at point: CGPoint) async -> Bool {
        guard isReady,
            let arguments = prepare(.insertPictures, [pictures.map(\.page), Double(point.x), Double(point.y)])
        else { return false }
        let answer = await run("return \(EditorPageFunction.insertPictures.expression)", arguments, within: flushLimit)
        guard case .value(let box) = answer else { return false }
        return box.value as? Bool == true
    }

    // MARK: Page calls

    /// Calls a function of `window.editor` in the page, with a value for each of its arguments.
    ///
    /// The callers check that the page is ready first.
    private func call(_ function: EditorPageFunction, _ values: Any...) {
        callPage(function, values)
    }

    /// Calls `function`, unless `values` are not one for each of its arguments, which sends nothing.
    func callPage(_ function: EditorPageFunction, _ values: [Any], asserting: Bool = true) {
        guard let arguments = prepare(function, values, asserting: asserting) else { return }
        webView.callAsyncJavaScript(
            "return \(function.expression)", arguments: arguments, in: nil, in: .page
        ) { _ in }
    }

    /// The arguments of a call to the page, or `nil` when it must not be made.
    private func prepare(_ function: EditorPageFunction, _ values: [Any], asserting: Bool = true) -> [String: Any]? {
        guard let arguments = function.named(values, asserting: asserting) else { return nil }
        onPageCall?(function)
        return arguments
    }

    @discardableResult
    public func show(_ markdown: String) -> Int {
        generation += 1
        pageText.show(markdown, generation: generation)
        hasText = true
        if isReady { pushText() }
        return generation
    }

    private func pushText() {
        let function = loadedOnce ? EditorPageFunction.reload : .load
        let pushed = generation
        // A page that loads again after its process ended starts the showing's reports again from this text.
        let text = pageText.text(of: pushed) ?? ""
        pageText.show(text, generation: pushed)
        guard let arguments = prepare(function, [text, pushed, true]) else { return }
        loadedOnce = true
        textIsShown = false
        webView.callAsyncJavaScript(
            "return \(function.expression)", arguments: arguments, in: nil, in: .page
        ) { [weak self] result in
            var ran = true
            // A load that threw ran in the page, and may have shown part of the text, so the page is asked for it. A
            // call that did not reach the page, as when its process ended, showed nothing.
            if case .failure(let error) = result,
                (error as NSError).domain != WKError.errorDomain
                    || (error as NSError).code != WKError.javaScriptExceptionOccurred.rawValue
            {
                ran = false
            }
            self?.pushAnswered(generation: pushed, ran: ran)
        }
    }

    /// Takes the page's answer to the push of the text shown as `pushed`.
    ///
    /// The page holds the text of the newest showing only once it answers that push: an answer to an earlier one,
    /// which a later `show` has replaced, says the page ran that load and may hold some of its text, and no more.
    func pushAnswered(generation pushed: Int, ran: Bool) {
        guard ran else { return }
        hasShownText = true
        if pushed == generation { textIsShown = true }
    }

    func format(_ format: Format, argument: String? = nil) {
        guard takesInput else { return }
        let command = format.command
        call(.format, command.name, (argument ?? command.argument).map { $0 as Any } ?? NSNull(), generation)
    }

    /// Sets a link's address on the selection, or takes the link off when `address` is `nil`.
    func link(_ address: String?) {
        guard takesInput else { return }
        call(.format, "link", address.map { $0 as Any } ?? NSNull(), generation)
    }

    /// The address the page would make of `input`, or `nil` when it is not one it can link.
    func normalizedAddress(_ input: String) async -> String? {
        guard isReady, let arguments = prepare(.normalizeLinkAddress, [input]) else { return nil }
        let result = try? await webView.callAsyncJavaScript(
            "return \(EditorPageFunction.normalizeLinkAddress.expression)",
            arguments: arguments, in: nil, contentWorld: .page)
        return result as? String
    }

    func undo() {
        guard takesInput else { return }
        call(.undo, generation)
    }

    func redo() {
        guard takesInput else { return }
        call(.redo, generation)
    }

    /// The text's own history, which Edit > Undo and Redo follow, or `nil` while the title's field holds the keyboard.
    var typingHistory: TypingHistory? {
        guard takesInput, !titleHoldsKeyboard else { return nil }
        return TypingHistory(
            canUndo: caret.state.canUndo, canRedo: caret.state.canRedo, undo: { [weak self] in self?.undo() },
            redo: { [weak self] in self?.redo() })
    }

    /// Tells Edit > Undo and Redo to read the history again.
    private func historyChanged() {
        NotificationCenter.default.post(name: .typingHistoryDidChange, object: webView)
    }

    func focus() {
        guard takesInput else { return }
        webView.window?.makeFirstResponder(webView)
        call(.focus)
    }

    public func goToHeading(at index: Int, text: String) {
        guard takesInput else { return }
        webView.window?.makeFirstResponder(webView)
        call(.goToHeading, index, text)
    }

    /// Sets the item's text as the Editor settings say, now and each time the page loads again.
    func apply(_ settings: EditorTextSettings) {
        guard settings != self.settings else { return }
        self.settings = settings
        // The page's `spellcheck` marks nothing unless WebKit's own spell checking is on.
        setWebKitChoice("toggleContinuousSpellChecking:", on: settings.checksSpelling)
        if isReady { sendSettings() }
    }

    private func sendSettings() {
        guard let settings else { return }
        call(.setSettings, settings.page)
    }

    // MARK: The heading

    /// Draws the heading as `heading` says, now and each time the page loads again.
    func apply(_ heading: EditorHeading) {
        guard heading != self.heading else { return }
        self.heading = heading
        if isReady { sendHeading() }
        headingPlace.isDrawn = titleIsShown
    }

    private func sendHeading() {
        guard let heading else { return }
        call(.setHeading, heading.page)
    }

    public func setTitle(_ title: String) {
        self.title = title
        if isReady { pushTitle() }
    }

    /// Shows the title in place of whatever the field holds, and says once the page has drawn it.
    private func pushTitle() {
        guard let title, let arguments = prepare(.showTitle, [title, NSNull()]) else { return }
        let caret = titleCaret
        webView.callAsyncJavaScript(
            "return \(EditorPageFunction.showTitle.expression)",
            arguments: arguments, in: nil, in: .page
        ) { [weak self] result in
            guard let self, case .success = result else { return }
            self.titleIsShown = true
            self.hasShownATitle = true
            self.headingPlace.isDrawn = self.heading != nil
            if let caret, self.titleCaret == caret { self.focusTitle(caret) }
        }
    }

    public func offerTitle(_ title: String, replacing expected: String) async -> TitleShown {
        // A page that is not ready has no field the person could have typed in, and takes the title as it loads.
        guard isReady, self.title != nil else {
            setTitle(title)
            return .shown
        }
        guard let arguments = prepare(.showTitle, [title, expected]) else { return .unanswered }
        // The session waits for the answer and saves nothing meanwhile, so a page that does not answer in time counts
        // as one that did not take the title.
        let answer = await run("return \(EditorPageFunction.showTitle.expression)", arguments, within: flushLimit)
        guard case .value(let box) = answer else { return .unanswered }
        switch box.value as? String {
        case "shown":
            self.title = title
            return .shown
        case "typed": return .typed
        case "composing": return .composing
        default:
            // The page did not take the title, as when its process ended under the call. It keeps the title the
            // session holds, which it shows again as it loads, and the session offers this one again.
            return .unanswered
        }
    }

    /// Gives the title the keyboard once the page shows it, with the caret or the selection at `range` of its UTF-16
    /// text, as when a new item's page becomes the item's page while the person is in its title.
    func takeKeyboardInTitle(at range: Range<Int>) {
        titleCaret = range
        if headingPlace.isDrawn { focusTitle(range) }
    }

    private func focusTitle(_ range: Range<Int>) {
        titleCaret = nil
        guard takesInput else { return }
        webView.window?.makeFirstResponder(webView)
        call(.focusTitle, range.lowerBound, range.upperBound)
    }

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "ItemEditor", category: "ItemEditor")

    /// Lets the page's sheet show behind the text, so the text sits on the same ground as the heading above it.
    ///
    /// The page itself is transparent, but the web view fills its frame with the system's text background, which in
    /// dark mode is darker than the sheet. WebKit offers that choice on the Mac only as an undeclared setter, which
    /// key-value coding reaches through the key, so it is used only when the web view answers to it, and a missing one
    /// is logged as a fault.
    private func showSheetThrough() {
        webView.underPageBackgroundColor = .clear
        guard webView.responds(to: NSSelectorFromString("_setDrawsBackground:")) else {
            Self.log.fault("WebKit no longer offers _setDrawsBackground:, so the text sits on its own background.")
            return
        }
        webView.setValue(false, forKey: "drawsBackground")
    }

    /// Keeps off the WebKit text checking that changes words as they are typed: smart quotes and dashes, text
    /// replacement and automatic spelling correction.
    ///
    /// WebKit's follow the Mac's keyboard settings, not the Editor settings, and know nothing of Markdown, so they would
    /// curl a quote or replace a word in a code span or a link. InkKit's smart quotes, which the Editor settings turn
    /// on, change only ordinary text as it is typed. WebKit keeps these choices for the whole app, and a web process
    /// takes them as it starts, so each editor sets them before its page loads. WebKit declares none of the setters in
    /// a public header, and offers spelling correction only as the menu's toggle, so each is used only when the web
    /// view answers to it, and a missing one is logged as a fault.
    private func keepTypedWordsAsTyped() {
        for (setter, key) in [
            ("setAutomaticQuoteSubstitutionEnabled:", "automaticQuoteSubstitutionEnabled"),
            ("setAutomaticDashSubstitutionEnabled:", "automaticDashSubstitutionEnabled"),
            ("setAutomaticTextReplacementEnabled:", "automaticTextReplacementEnabled"),
        ] {
            guard webView.responds(to: NSSelectorFromString(setter)) else {
                Self.log.fault("WebKit no longer offers \(setter, privacy: .public), so it may change typed words.")
                continue
            }
            webView.setValue(false, forKey: key)
        }
        setWebKitChoice("toggleAutomaticSpellingCorrection:", on: false)
    }

    /// Turns the WebKit choice behind a menu toggle, such as Check Spelling While Typing, on or off.
    ///
    /// WebKit says whether a choice is on only by validating its menu item, and says nothing it can't vouch for: once a
    /// page has loaded, it disables the spelling correction item until the text has focus. A choice it can't read is
    /// left as it is and logged, never toggled blind.
    private func setWebKitChoice(_ action: String, on: Bool) {
        let selector = NSSelectorFromString(action)
        guard webView.responds(to: selector) else {
            Self.log.fault("WebKit no longer offers \(action, privacy: .public), so the editor can't set it.")
            return
        }
        let item = NSMenuItem(title: "", action: selector, keyEquivalent: "")
        guard webView.validateUserInterfaceItem(item) else {
            Self.log.fault("WebKit can't say whether \(action, privacy: .public) is on, so the editor left it.")
            return
        }
        if (item.state == .on) != on { webView.perform(selector, with: nil) }
    }

    // MARK: Find

    /// Finds `query` in the page: the first match at or after the selection, or the next or previous one.
    ///
    /// Find selects and highlights only, so it runs on a read-only or locked page too.
    ///
    /// The page runs one find at a time. New words replace the finds still waiting, since each searches the whole text
    /// and only the newest words matter, so typing in the find bar never queues a search of a long text per key.
    func find(_ query: String, direction: FindDirection? = nil) {
        findQuery = query
        if direction == nil { waitingFinds.removeAll() }
        waitingFinds.append((query, direction?.rawValue))
        runNextFind()
    }

    private func runNextFind() {
        guard isReady, !findIsRunning, !waitingFinds.isEmpty else { return }
        let (query, direction) = waitingFinds.removeFirst()
        guard let arguments = prepare(.find, [query, direction.map { $0 as Any } ?? NSNull()]) else { return }
        findIsRunning = true
        webView.callAsyncJavaScript(
            "return \(EditorPageFunction.find.expression)", arguments: arguments, in: nil, in: .page
        ) { [weak self] _ in
            guard let self else { return }
            self.findIsRunning = false
            self.runNextFind()
        }
    }

    /// Closes find: the highlights go, and the selected match stays selected.
    func closeFind() {
        findQuery = nil
        waitingFinds.removeAll()
        found.text = nil
        if isReady { call(.closeFind) }
    }

    /// Keeps a match find selects out from under the app's controls over the top of the page, `inset` points high.
    func setTopInset(_ inset: Double) {
        guard inset != topInset else { return }
        topInset = inset
        if isReady { call(.setTopInset, inset) }
    }

    func refreshLinks() {
        guard isReady else { return }
        call(.linksChanged)
    }

    private func setHostActive(_ active: Bool) {
        guard isReady else { return }
        call(.setHostActive, active)
    }

    // MARK: Handing over

    public func handOver() async -> PageHandOver<HandedOverText> {
        // A page that has not taken in the text yet, such as one still loading for the first time, has shown nothing
        // the person could have changed. Waiting for it would only fail when it is slow, as on a busy Mac, and report
        // typing that never was. One that loads again after it ended may have held typing, so it is still asked.
        guard hasText, hasShownText else { return .nothing }
        // While the app waits for the whole text, it holds no report, so the page hands its text over.
        let handed = await handOver(
            .flush, values: { [self.generation, self.pageText.sequence(of: self.generation) ?? -1] },
            reading: { FlushAnswer(page: $0) })
        switch handed {
        case .nothing: return .nothing
        case .failed(let reason): return .failed(reason)
        case .text(let answer):
            // A page that loads again after its process ended shows this text, as it does after a report.
            _ = pageText.take(answer.text.markdown, generation: answer.text.generation, sequence: answer.sequence)
            return .text(answer.text)
        }
    }

    public func handOverTitle() async -> PageHandOver<String> {
        // A page that has never shown a title, such as one still loading for the first time, has none the person
        // could have changed. One that loads again after it ended may have held typing, so it is still asked.
        guard title != nil, hasShownATitle else { return .nothing }
        let handed = await handOver(.flushTitle, values: { [] }, reading: { $0 as? String })
        if case .text(let text) = handed { title = text }
        return handed
    }

    /// Asks the page for what `function` hands over, again while the page says it is composing or importing.
    private func handOver<Text>(
        _ function: EditorPageFunction, values: () -> [Any], reading read: (Any) -> Text?
    ) async -> PageHandOver<Text> {
        // A page that just failed to answer for one field is not waited on again for the other.
        if let lastFailure, lastFailure.function != function,
            ContinuousClock.now - lastFailure.at < failureMemory
        {
            return .failed(lastFailure.reason)
        }
        let handed = await ask(function, values: values, reading: read)
        if case .failed(let reason) = handed { lastFailure = (reason, ContinuousClock.now, function) }
        return handed
    }

    /// Only an answer of nothing says the page holds nothing to hand over.
    ///
    /// An answer the app cannot read may stand for typing, so it fails.
    private func ask<Text>(
        _ function: EditorPageFunction, values: () -> [Any], reading read: (Any) -> Text?
    ) async -> PageHandOver<Text> {
        let clock = ContinuousClock()
        let deadline = clock.now + flushLimit
        while clock.now < deadline {
            guard isReady else {
                try? await Task.sleep(for: .milliseconds(50))
                continue
            }
            // The page's own error listener hears an exception thrown into a script the app runs only as "Script
            // error.", so the script answers it as a refusal instead.
            let script = """
                try { return \(function.expression) }
                catch (error) { return { commandError: 'exception', message: String(error) } }
                """
            guard let arguments = prepare(function, values()) else { return ranIntoAProblem() }
            switch await run(script, arguments, within: deadline - clock.now) {
            case .value(let box):
                guard let value = box.value, !(value is NSNull) else { return .nothing }
                if let text = read(value) { return .text(text) }
                if let refusal = value as? [String: Any], let code = refusal["commandError"] as? String,
                    Self.passingRefusals.contains(code)
                {
                    try? await Task.sleep(for: .milliseconds(50))
                    continue
                }
                return ranIntoAProblem()
            case .failedInPage:
                return ranIntoAProblem()
            case .notRun:
                // The call did not reach the page, as when its process ended: asking again finds the page back or gone.
                try? await Task.sleep(for: .milliseconds(50))
            case .noAnswer:
                return stoppedResponding()
            }
        }
        return stoppedResponding()
    }

    private func ranIntoAProblem<Text>() -> PageHandOver<Text> {
        .failed(
            Words.reasonPageProblem.string)
    }

    private func stoppedResponding<Text>() -> PageHandOver<Text> {
        .failed(
            Words.reasonPageStopped.string)
    }

    private enum Answer: @unchecked Sendable {
        case value(Box)
        case failedInPage
        case notRun
        case noAnswer
    }

    /// A value from the page.
    ///
    /// It is read once, on the main actor.
    private struct Box: @unchecked Sendable {
        let value: Any?
    }

    /// Runs `script` in the page and gives its answer, or says it did not answer within `limit`.
    private func run(_ script: String, _ arguments: [String: Any], within limit: Duration) async -> Answer {
        let webView = webView
        let asking = Task { @MainActor [script] () -> Answer in
            nonisolated(unsafe) let arguments = arguments
            do {
                let value = try await webView.callAsyncJavaScript(
                    script, arguments: arguments, in: nil, contentWorld: .page)
                return .value(Box(value: value))
            } catch {
                let code = (error as NSError).code
                let inPage =
                    (error as NSError).domain == WKError.errorDomain
                    && [
                        WKError.javaScriptExceptionOccurred.rawValue,
                        WKError.javaScriptResultTypeIsUnsupported.rawValue,
                    ]
                    .contains(code)
                return inPage ? .failedInPage : .notRun
            }
        }
        return await TaskWait.value(of: asking, within: limit) ?? .noAnswer
    }

    // MARK: From the page

    fileprivate func receive(_ message: EditorMessage) {
        switch message {
        case .ready:
            isReady = true
            call(.setItem, itemID)
            // Before the text, so it is drawn as the person set it from the start.
            sendSettings()
            sendHeading()
            pushTitle()
            if hasText { pushText() }
            if topInset > 0 { call(.setTopInset, topInset) }
            // A page that loads again after its process ended finds the words the find bar still shows.
            if let findQuery { find(findQuery) }
        case .changed(let markdown, let messageGeneration, let sequence):
            guard pageText.take(markdown, generation: messageGeneration, sequence: sequence) else { return }
            handlers.changed(pageText.text(of: messageGeneration) ?? markdown, messageGeneration)
        case .spliced(let splice):
            switch pageText.apply(splice) {
            case .text(let text): handlers.changed(text, splice.generation)
            case .ignored: break
            case .askForWholeText: askForWholeText(of: splice.generation)
            }
        case .titleChanged(let text):
            title = text
            handlers.titleChanged(text)
        case .titleVisibility(let visible):
            headingPlace.titleIsVisible = visible
        case .titleFocus(let focused):
            titleHoldsKeyboard = focused
            historyChanged()
        case .findState(let text):
            // A find the page ran before find closed reports after it.
            if findQuery != nil { found.text = text }
        case .outline(let headings):
            guard !webView.locked else { return }
            outline.headings = headings
        case .headingInView(let index):
            guard !webView.locked else { return }
            outline.current = index
        case .state(let state):
            caret.state = state
            historyChanged()
        case .openLink(let href):
            Self.openExternally(href)
        case .openItemLink(let item, let link):
            handlers.openItemLink(item, link)
        case .copy(let text):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        case .hiddenText(let text):
            handlers.hiddenText(text)
        case .filesLeftOut(let reason):
            handlers.filesLeftOut(reason)
        case .picturesNotPlaced(let pictures):
            handlers.picturesNotPlaced(pictures)
        case .error(let message):
            handlers.failed(message)
        case .diagnostic:
            break
        }
    }

    /// Asks the page for the whole text of showing `generation`, after a change the app could not apply.
    ///
    /// A page that is not ready loads the showing's text again as it becomes ready.
    private func askForWholeText(of generation: Int) {
        guard isReady else { return }
        call(.resendText, generation)
    }

    /// A change from the page did not decode, so the text held may be behind the page's.
    fileprivate func unreadableSplice(of showing: Int?) {
        let showing = showing ?? generation
        if pageText.doubt(showing) { askForWholeText(of: showing) }
    }

    /// The page's process ended: the page loads again, and the person is told that typing may be lost.
    func processEnded() {
        let hadText = hasText
        isReady = false
        loadedOnce = false
        textIsShown = false
        titleIsShown = false
        headingPlace.isDrawn = false
        headingPlace.titleIsVisible = true
        titleHoldsKeyboard = false
        findIsRunning = false
        found.text = nil
        forgetOutline()
        if hadText { handlers.pageLost() }
        loadPage()
    }

    /// Opens a web, mail or phone address in the system's own app, and nothing else.
    static func openExternally(_ href: String) {
        guard let url = URL(string: href), let scheme = url.scheme?.lowercased(),
            ["http", "https", "mailto", "tel"].contains(scheme)
        else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: Message routing

    /// Holds the web view's handlers apart from the controller, so the web view does not keep it alive.
    @MainActor
    private final class Router: NSObject, WKScriptMessageHandler, WKScriptMessageHandlerWithReply, WKNavigationDelegate,
        WKUIDelegate
    {
        weak var controller: EditorPageController?

        init(controller: EditorPageController) {
            self.controller = controller
        }

        func userContentController(
            _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
        ) {
            guard let controller else { return }
            guard let decoded = EditorMessage(body: message.body) else {
                // A change that did not decode still holds the person's text, so it is kept, never dropped.
                if let text = EditorMessage.unreadableChange(message.body) { controller.handlers.hiddenText(text) }
                if EditorMessage.isUnreadableSplice(message.body) {
                    controller.unreadableSplice(of: (message.body as? [String: Any])?["generation"] as? Int)
                }
                return
            }
            controller.receive(decoded)
        }

        func userContentController(
            _ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
            replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void
        ) {
            guard let controller, let request = ItemRequest(body: message.body) else { return replyHandler(nil, nil) }
            Task { replyHandler(await controller.handlers.request(request), nil) }
        }

        func webView(
            _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            // Only the bundled page itself, once. A link in the text opens through the app, never in this view.
            let allowed =
                navigationAction.request.url == controller?.pageURL
                && [.other, .reload].contains(navigationAction.navigationType)
            decisionHandler(allowed ? .allow : .cancel)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            controller?.processEnded()
        }

        func webView(
            _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            nil
        }
    }
}
