import AppKit
import BrowserCore
import BrowserDesign
import Foundation
import Testing
import WebKit

@testable import ItemEditor

/// The Editor settings reach the open item's text: its fonts, size and width, and how typing behaves.
@MainActor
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
        #expect(await model.controller.handOver() == .nothing, "No setting changes the item's text.")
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
        #expect(await model.controller.handOver() == .nothing)
        // The controller skips a setter WebKit no longer offers, so this is what notices: reading the key of a
        // missing setter would end the test run with an exception instead of failing this test.
        for (setter, key) in [
            ("setAutomaticQuoteSubstitutionEnabled:", "automaticQuoteSubstitutionEnabled"),
            ("setAutomaticDashSubstitutionEnabled:", "automaticDashSubstitutionEnabled"),
        ] {
            try #require(web.responds(to: NSSelectorFromString(setter)), "WebKit no longer offers \(setter)")
            #expect(web.value(forKey: key) as? Bool == false)
        }

        _ = try await web.callAsyncJavaScript(
            """
            const surface = document.querySelector('[contenteditable="true"]')
            surface.focus()
            const range = document.createRange()
            range.selectNodeContents(surface)
            range.collapse(false)
            getSelection().removeAllRanges()
            getSelection().addRange(range)
            """, arguments: [:], in: nil, contentWorld: .page)
        for character in " \"hi\" it's a -- b" {
            let text = String(character)
            let event = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text,
                    isARepeat: false, keyCode: 0))
            web.keyDown(with: event)
            try await Task.sleep(for: .milliseconds(30))
        }
        let typed = smartQuotes ? " “hi” it’s a – b" : " \"hi\" it's a -- b"
        let expected = body.replacingOccurrences(of: "\n", with: typed + "\n")
        #expect(await eventually { document.current?.body == expected }, "The typing is saved as the setting says.")
        #expect(document.current?.body == expected)
    }

    /// Whether the editor's root comes to hold `value` for the token `name`.
    private func page(_ model: EditorModel, has name: String, _ value: String) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(10)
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
