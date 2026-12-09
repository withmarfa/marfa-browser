import AppKit
import BrowserCore
import BrowserDesign
import Foundation
import Testing
import WebKit

@testable import ItemEditor

/// The Editor settings reach the open item's text: its fonts, size and width, and how typing behaves.
///
/// The suite runs one test at a time, so its tests do not change WebKit's text checking choices, which are the whole
/// app's, under one another. The package's other web view suites still run beside it.
@MainActor
@Suite(.serialized)
struct EditorSettingsTests {
    private let fonts = FontCatalogue(families: ["Charter", "Menlo"], monospaced: ["Menlo"])

    @Test func aFamilyThatIsInstalledIsUsedAndOneThatIsGoneFallsBackToTheMacsOwn() throws {
        let defaults = try Defaults()
        defer { defaults.remove() }
        let preferences = AppPreferences(defaults: defaults.store)
        #expect(EditorTextSettings(preferences, fonts: fonts).font == nil, "The default is the Mac's own font.")
        #expect(EditorTextSettings(preferences, fonts: fonts).codeFont == nil)

        preferences.editorFont = "Charter"
        preferences.editorCodeFont = "Menlo"
        #expect(EditorTextSettings(preferences, fonts: fonts).font == "Charter")
        #expect(EditorTextSettings(preferences, fonts: fonts).codeFont == "Menlo")

        preferences.editorFont = "Gone Sans"
        preferences.editorCodeFont = "Charter"
        let fallen = EditorTextSettings(preferences, fonts: fonts)
        #expect(fallen.font == nil, "A family no longer installed is drawn in the Mac's own font.")
        #expect(fallen.codeFont == nil, "A family with no fixed-width face is not used for code.")
        #expect(preferences.editorFont == "Gone Sans", "The choice itself is kept as made.")
    }

    @Test func theSizeWidthAndTypingFollowTheSettings() throws {
        let defaults = try Defaults()
        defer { defaults.remove() }
        let preferences = AppPreferences(defaults: defaults.store)
        let standard = EditorTextSettings(preferences, fonts: fonts)
        #expect(standard.textSize == AppPreferences.defaultEditorTextSize)
        #expect(standard.pageWidth == Double(PageWidth.reading.rawValue))
        #expect(standard.checksSpelling && !standard.smartQuotes && standard.continuesLists)

        preferences.editorTextSize = 20
        preferences.editorPageWidth = .narrow
        preferences.checksSpelling = false
        preferences.usesSmartQuotes = true
        preferences.continuesLists = false
        let changed = EditorTextSettings(preferences, fonts: fonts)
        #expect(changed.textSize == 20)
        #expect(changed.pageWidth == Double(PageWidth.narrow.rawValue))
        #expect(!changed.checksSpelling && changed.smartQuotes && !changed.continuesLists)
        preferences.editorPageWidth = .wide
        #expect(EditorTextSettings(preferences, fonts: fonts).pageWidth == Double(PageWidth.sound.rawValue))
    }

    @Test func theEditorSendsTheSettingsWhenItsPageLoadsAndAgainWhenOneChanges() async throws {
        let scratch = Scratch()
        let defaults = try Defaults()
        defer {
            scratch.remove()
            defaults.remove()
        }
        let preferences = AppPreferences(defaults: defaults.store)
        preferences.editorFont = "Helvetica Neue"
        preferences.editorTextSize = 18
        preferences.editorPageWidth = .wide
        preferences.checksSpelling = false
        let body = "She said \"hello\" -- fine.\n\n- one\n- two\n"
        let document = FakeDocument(item(body: body))
        let folder = try #require(ItemEditor.pageFolder)
        let model = EditorModel(
            folder: folder, document: document, unsavedText: UnsavedText(), links: NoLinks(),
            navigation: NavigationHub(), rescue: scratch.rescue, preferences: preferences)
        await model.start()
        defer { Task { await model.stop() } }

        #expect(await page(model, has: "--inkkit-font-family", "\"Helvetica Neue\", sans-serif"))
        #expect(await style(model, "--inkkit-monospace-font") == "ui-monospace, monospace")
        #expect(await style(model, "--inkkit-font-size") == "18px")
        #expect(await style(model, "--inkkit-reading-width") == "\(Int(PageWidth.sound.rawValue))px")
        #expect(await spellcheck(model) == "false")

        preferences.editorFont = "Not A Family On Any Mac"
        preferences.editorCodeFont = "Menlo"
        preferences.editorTextSize = 22
        preferences.editorPageWidth = .narrow
        preferences.checksSpelling = true
        #expect(await page(model, has: "--inkkit-font-size", "22px"), "An open item follows a setting as it changes.")
        #expect(await style(model, "--inkkit-font-family") == "-apple-system, sans-serif")
        #expect(await style(model, "--inkkit-monospace-font") == "\"Menlo\", monospace")
        #expect(await style(model, "--inkkit-reading-width") == "\(Int(PageWidth.narrow.rawValue))px")
        #expect(await spellcheck(model) == "true")

        preferences.usesSmartQuotes = true
        preferences.continuesLists = false
        #expect(await page(model, has: "--inkkit-font-size", "22px"))
        #expect(await model.controller.loaded() == .nothing, "No setting changes the item's text.")
        #expect(document.saves.isEmpty)
    }

    @Test func theHighlightIsTheDesignsYellowUntilAnotherColourOrTheAccentIsChosen() throws {
        let defaults = try Defaults()
        defer { defaults.remove() }
        let preferences = AppPreferences(defaults: defaults.store)
        let standard = try #require(EditorTextSettings(preferences, fonts: fonts).highlight)
        #expect(standard.light == "#ffcc0061", "The Mac's yellow at the strength of the design's highlight.")
        #expect(standard.dark != standard.light, "The Mac's yellow has a dark value of its own.")

        preferences.highlight = .blue
        #expect(EditorTextSettings(preferences, fonts: fonts).highlight?.light == "#0088ff61")

        preferences.highlight = .accent
        preferences.accent = .custom(ColourValue(red: 1, green: 0, blue: 0.5))
        let accent = try #require(EditorTextSettings(preferences, fonts: fonts).highlight)
        #expect(accent.light == "#ff008061")
        #expect(accent.dark == "#ff008061", "A colour of the person's own is the same in dark.")
    }

    @Test func theOpenItemDrawsItsHighlightsInTheChosenColourAndKeepsItsText() async throws {
        let scratch = Scratch()
        let defaults = try Defaults()
        defer {
            scratch.remove()
            defaults.remove()
        }
        let preferences = AppPreferences(defaults: defaults.store)
        let body = "A ==marked== word.\n"
        let document = FakeDocument(item(body: body))
        let model = EditorModel(
            folder: try #require(ItemEditor.pageFolder), document: document, unsavedText: UnsavedText(),
            links: NoLinks(), navigation: NavigationHub(), rescue: scratch.rescue, preferences: preferences)
        await model.start()
        defer { Task { await model.stop() } }
        model.controller.webView.appearance = NSAppearance(named: .aqua)

        #expect(await page(model, has: "--marfa-highlight", "light-dark(#ffcc0061, #ffd60061)"))
        #expect(await markBackground(model) == "rgba(255, 204, 0, 0.38)")

        preferences.highlight = .green
        #expect(await page(model, has: "--marfa-highlight", "light-dark(#34c75961, #30d15861)"))
        #expect(await markBackground(model) == "rgba(52, 199, 89, 0.38)")
        model.controller.webView.appearance = NSAppearance(named: .darkAqua)
        #expect(await markBackground(model, becomes: "rgba(48, 209, 88, 0.38)"))

        #expect(await model.controller.loaded() == .nothing, "A highlight's colour never changes the item's text.")
        #expect(document.saves.isEmpty)
    }

    /// Only the Editor settings decide what typed quotes and dashes become.
    ///
    /// Typing through the web view, as the keyboard does, meets WebKit's own smart quotes and dashes, which follow the
    /// Mac's keyboard settings. Those stay off, InkKit's follow the setting, and text the item held stays as it was.
    @Test(arguments: [false, true])
    func typedQuotesAndDashesFollowOnlyTheSmartQuotesSetting(smartQuotes: Bool) async throws {
        let scratch = Scratch()
        let defaults = try Defaults()
        defer {
            scratch.remove()
            defaults.remove()
        }
        let preferences = AppPreferences(defaults: defaults.store)
        preferences.usesSmartQuotes = smartQuotes
        let body = "Held \"as\" -- it was\n"
        let document = FakeDocument(item(body: body))
        let model = EditorModel(
            folder: try #require(ItemEditor.pageFolder), document: document, unsavedText: UnsavedText(),
            links: NoLinks(), navigation: NavigationHub(), rescue: scratch.rescue, preferences: preferences)
        await model.start()
        defer { Task { await model.stop() } }
        let web = model.controller.webView
        #expect(await model.controller.loaded() == .nothing)
        // The controller skips a setter WebKit no longer offers, so this is what notices: reading the key of a
        // missing setter would end the test run with an exception instead of failing this test.
        for (setter, key) in [
            ("setAutomaticQuoteSubstitutionEnabled:", "automaticQuoteSubstitutionEnabled"),
            ("setAutomaticDashSubstitutionEnabled:", "automaticDashSubstitutionEnabled"),
        ] {
            try #require(web.responds(to: NSSelectorFromString(setter)), "WebKit no longer offers \(setter)")
            #expect(web.value(forKey: key) as? Bool == false)
        }

        try await type(" \"hi\" it's a -- b", into: web)
        let typed = smartQuotes ? " “hi” it’s a – b" : " \"hi\" it's a -- b"
        let expected = body.replacingOccurrences(of: "\n", with: typed + "\n")
        #expect(
            await eventually(timeout: .seconds(60)) { document.current?.body == expected },
            "The typing is saved as the setting says.")
        #expect(document.current?.body == expected)
    }

    /// Check Spelling turns WebKit's own spelling marks on and off, as the page loads and while it is open.
    ///
    /// The page's `spellcheck` alone marks nothing: WebKit's continuous spell checking is off for the app until it is
    /// turned on.
    @Test func checkSpellingTurnsWebKitsSpellingOnAndOff() async throws {
        let scratch = Scratch()
        let defaults = try Defaults()
        defer {
            scratch.remove()
            defaults.remove()
        }
        let preferences = AppPreferences(defaults: defaults.store)
        let model = EditorModel(
            folder: try #require(ItemEditor.pageFolder), document: FakeDocument(item(body: "Text\n")),
            unsavedText: UnsavedText(), links: NoLinks(), navigation: NavigationHub(), rescue: scratch.rescue,
            preferences: preferences)
        await model.start()
        defer { Task { await model.stop() } }
        let web = model.controller.webView
        #expect(await model.controller.loaded() == .nothing)
        let spelling = "toggleContinuousSpellChecking:"
        try #require(web.responds(to: NSSelectorFromString(spelling)), "WebKit no longer offers \(spelling)")
        #expect(Self.state(of: spelling, in: web) == true, "Check Spelling is on by default.")

        preferences.checksSpelling = false
        #expect(await eventually { Self.state(of: spelling, in: web) == false }, "An open item follows the setting.")
        preferences.checksSpelling = true
        #expect(await eventually { Self.state(of: spelling, in: web) == true })
    }

    /// WebKit's automatic spelling correction and text replacement rewrite words as they are typed, code included,
    /// so the editor keeps them off whatever the Mac's settings say.
    @Test func webKitNeverCorrectsOrReplacesTypedWords() async throws {
        let scratch = Scratch()
        let defaults = try Defaults()
        defer {
            scratch.remove()
            defaults.remove()
        }
        // Both on for the app first, as the Mac's defaults leave them, through a web view whose page never loads.
        let other = WKWebView()
        let correction = "toggleAutomaticSpellingCorrection:"
        try #require(other.responds(to: NSSelectorFromString(correction)), "WebKit no longer offers \(correction)")
        try #require(
            other.responds(to: NSSelectorFromString("setAutomaticTextReplacementEnabled:")),
            "WebKit no longer offers setAutomaticTextReplacementEnabled:")
        if Self.state(of: correction, in: other) == false { other.perform(NSSelectorFromString(correction), with: nil) }
        other.setValue(true, forKey: "automaticTextReplacementEnabled")
        #expect(Self.state(of: correction, in: other) == true)
        #expect(other.value(forKey: "automaticTextReplacementEnabled") as? Bool == true)

        let preferences = AppPreferences(defaults: defaults.store)
        let body = "Text\n"
        let document = FakeDocument(item(body: body))
        let model = EditorModel(
            folder: try #require(ItemEditor.pageFolder), document: document, unsavedText: UnsavedText(),
            links: NoLinks(), navigation: NavigationHub(), rescue: scratch.rescue, preferences: preferences)
        #expect(Self.state(of: correction, in: WKWebView()) == false, "Correction is off for the app.")
        #expect(other.value(forKey: "automaticTextReplacementEnabled") as? Bool == false)
        await model.start()
        defer { Task { await model.stop() } }
        let web = model.controller.webView
        #expect(await model.controller.loaded() == .nothing)
        #expect(Self.state(of: "toggleContinuousSpellChecking:", in: web) == true)

        try await type(" omw Thier done", into: web)
        let expected = "Text omw Thier done\n"
        #expect(
            await eventually(timeout: .seconds(60)) { document.current?.body == expected },
            "Typed words are saved as typed.")
        #expect(document.current?.body == expected)
    }

    /// Whether WebKit's choice behind a menu action is on, or `nil` when WebKit cannot say now.
    private static func state(of action: String, in web: WKWebView) -> Bool? {
        let item = NSMenuItem(title: "", action: NSSelectorFromString(action), keyEquivalent: "")
        return web.validateUserInterfaceItem(item) ? item.state == .on : nil
    }

    /// Types `text` at the end of the page's text through the web view, one key at a time, as the keyboard does.
    private func type(_ text: String, into web: WKWebView) async throws {
        _ = try await web.callAsyncJavaScript(
            """
            const surface = document.querySelector('[contenteditable="true"]')
            surface.focus()
            const range = document.createRange()
            range.selectNodeContents(surface)
            range.collapse(false)
            getSelection().removeAllRanges()
            getSelection().addRange(range)
            window.typedInputs = 0
            surface.addEventListener('input', () => { window.typedInputs += 1 })
            """, arguments: [:], in: nil, contentWorld: .page)
        for (count, character) in text.enumerated() {
            let key = String(character)
            let event = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: 0, context: nil, characters: key, charactersIgnoringModifiers: key,
                    isARepeat: false, keyCode: 0))
            web.keyDown(with: event)
            // Each key waits for the page to take the one before, so a busy machine cannot drop or reorder them.
            let clock = ContinuousClock()
            let deadline = clock.now + .seconds(30)
            while clock.now < deadline {
                let taken =
                    try await web.callAsyncJavaScript(
                        "return window.typedInputs", arguments: [:], in: nil, contentWorld: .page) as? Int ?? 0
                if taken > count { break }
                try await Task.sleep(for: .milliseconds(10))
            }
        }
    }

    /// Whether the editor's root comes to hold `value` for the token `name`.
    private func page(_ model: EditorModel, has name: String, _ value: String) async -> Bool {
        let clock = ContinuousClock()
        // The first answer waits for the page to load, which a busy CI runner can take well over ten seconds to do.
        let deadline = clock.now + .seconds(60)
        while clock.now < deadline {
            if await style(model, name) == value { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    private func style(_ model: EditorModel, _ name: String) async -> String? {
        try? await model.controller.webView.callAsyncJavaScript(
            "return document.getElementById('editor').style.getPropertyValue(name)", arguments: ["name": name],
            in: nil, contentWorld: .page) as? String
    }

    /// The colour the page draws its first highlight's background in, once it is `expected`, or what it is after a wait.
    private func markBackground(_ model: EditorModel, becomes expected: String? = nil) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(10)
        while clock.now < deadline {
            if await markBackground(model) == expected { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    private func markBackground(_ model: EditorModel) async -> String? {
        try? await model.controller.webView.callAsyncJavaScript(
            "const mark = document.querySelector('mark'); return mark ? getComputedStyle(mark).backgroundColor : null",
            arguments: [:], in: nil, contentWorld: .page) as? String
    }

    private func spellcheck(_ model: EditorModel) async -> String? {
        try? await model.controller.webView.callAsyncJavaScript(
            "return document.querySelector('[contenteditable=\"true\"]')?.getAttribute('spellcheck') ?? null",
            arguments: [:], in: nil, contentWorld: .page) as? String
    }
}

/// A `UserDefaults` of its own for one test.
private struct Defaults {
    let name = "ItemEditorTests.\(UUID().uuidString)"
    let store: UserDefaults

    init() throws {
        store = try #require(UserDefaults(suiteName: name))
    }

    func remove() { UserDefaults.standard.removePersistentDomain(forName: name) }
}
