import AppKit
import Marfa
import MarfaAPI
import SwiftUI
import Synchronization
import TestSupport
import Testing

@testable import OwnerPages

private let instance = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"

/// A folder the Marfa changes only after a recent sign-in, and a number to move the keyboard to.
private let listing = """
    {"data":[
      {"key":"backup_path","description":"Where backups go","value":"/old","default":null,"stored":"/old",\
    "rule":"a folder","unreadable":false,"together":[],"secret":false},
      {"key":"audit_retention_days","description":"Days to keep audit entries","value":30,"default":90,"stored":30,\
    "rule":"whole days","unreadable":false,"together":[],"secret":false}
    ],"rules":[],"start_only":[]}
    """

private let config =
    "{\"instance_id\":\"\(instance)\",\"enforcement\":{},\"enforcement_revision\":\"r1\","
    + "\"types_without_writer\":[],\"secrets_set\":[],\"backup_path\":\"/old\",\"audit_retention_days\":30}"

/// Counts the times the owner was asked to confirm it is them.
private final class Asked: Sendable {
    private let times = Mutex(0)

    var count: Int { times.withLock { $0 } }

    func ask() { times.withLock { $0 += 1 } }
}

/// Two rows of the Settings page in a real window that is made but never shown, over a Marfa that asks for a recent
/// sign-in until the owner confirms it is them.
@MainActor @Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingRowConfirmTests {
    @MainActor private final class Rows {
        let window: NSWindow
        let server: ScriptedMarfa
        let settings: SettingsModel
        private let asking: Asked

        init(window: NSWindow, server: ScriptedMarfa, settings: SettingsModel, asked: Asked) {
            self.window = window
            self.server = server
            self.settings = settings
            self.asking = asked
        }

        /// How many times the owner was asked to confirm it is them.
        var asked: Int { asking.count }

        var sent: [String?] {
            server.requests(to: "/config").filter { $0.method == "PATCH" }.map { $0.json?["backup_path"] as? String }
        }

        func close() {
            window.close()
            server.stop()
        }

        /// The editable fields, top to bottom.
        var fields: [NSTextField] {
            var found: [NSTextField] = []
            func walk(_ view: NSView) {
                if let field = view as? NSTextField, field.isEditable { found.append(field) }
                view.subviews.forEach(walk)
            }
            window.contentView.map(walk)
            return found.sorted { $0.convert(NSPoint.zero, to: nil).y > $1.convert(NSPoint.zero, to: nil).y }
        }

        /// The elements of the window's accessibility tree, each with the words it reads.
        private var elements: [(element: NSObject, words: [String])] {
            var found: [(NSObject, [String])] = []
            func walk(_ element: Any) {
                guard let object = element as? NSObject else { return }
                var words: [String] = []
                for key in ["accessibilityLabel", "accessibilityTitle", "accessibilityValue"]
                where object.responds(to: NSSelectorFromString(key)) {
                    if let text = object.value(forKey: key) as? String, !text.isEmpty { words.append(text) }
                }
                found.append((object, words))
                // A SwiftUI container gives its children without conforming to `NSAccessibilityProtocol`.
                let children = NSSelectorFromString("accessibilityChildren")
                guard object.responds(to: children) else { return }
                for child in object.perform(children)?.takeUnretainedValue() as? [Any] ?? [] { walk(child) }
            }
            walk(window.contentView as Any)
            return found
        }

        func shows(_ words: String) -> Bool { elements.contains { $0.words.contains(words) } }

        /// Presses the button that reads `title`, as VoiceOver does.
        func press(_ title: String) throws {
            let button = try #require(elements.first { $0.words.contains(title) }?.element)
            let selector = NSSelectorFromString("accessibilityPerformPress")
            try #require(button.responds(to: selector))
            typealias Press = @convention(c) (AnyObject, Selector) -> Bool
            #expect(unsafeBitCast(button.method(for: selector), to: Press.self)(button, selector))
        }

        /// Moves the keyboard to `field`.
        func focus(_ field: NSTextField) async throws {
            window.makeFirstResponder(field)
            try await settle(window)
        }

        /// Types `text` into the field that has the keyboard.
        func type(_ text: String) async throws {
            let editor = try #require(window.firstResponder as? NSTextView)
            editor.selectAll(nil)
            editor.insertText(text, replacementRange: editor.selectedRange())
            try await settle(window)
        }

        func pressReturn() async throws {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                let event = try #require(
                    NSEvent.keyEvent(
                        with: type, location: .zero, modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                        context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false,
                        keyCode: 36))
                window.sendEvent(event)
            }
            try await settle(window)
        }
    }

    private func open() async throws -> Rows {
        let app = NSApplication.shared
        app.setValue(true, forKey: "accessibilityEnhancedUserInterface")
        app.setValue(true, forKey: "accessibilityEnabled")
        let asked = Asked()
        let server = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/config/settings"): .ok(listing)
            case ("GET", "/config"): .ok(config)
            case ("PATCH", "/config"): asked.count == 0 ? .recentSignInNeeded : .ok(config)
            default: .refusal(404, "not_found")
            }
        }
        let settings = SettingsModel(
            context: OwnerContext(
                server: try server.server(), grants: FixedGrants.everything, instanceID: instance,
                confirm: { _ throws(MarfaError) in asked.ask() }))
        await settings.reload()
        let entries = try #require(settings.listing?.settings)
        let window = KeyWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 400), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: VStack {
                ForEach(entries, id: \.key) { SettingRow(settings: settings, entry: $0) }
            })
        let rows = Rows(window: window, server: server, settings: settings, asked: asked)
        try await settle(window) { rows.fields.count == 2 }
        return rows
    }

    /// Types a folder into the first row and moves the keyboard to the second, as going to another page does.
    private func typeAndLeave(_ rows: Rows) async throws {
        let fields = rows.fields
        try await rows.focus(fields[0])
        try await rows.type("/Volumes/Backups")
        try #require(rows.settings.drafts["backup_path"] == "/Volumes/Backups")
        try await rows.focus(fields[1])
        try await settle(rows.window) {
            rows.settings.refusals["backup_path"] != nil || rows.settings.drafts["backup_path"] == nil
        }
        try await settle(rows.window)
    }

    @Test func aFieldLosingFocusShowsNoSheetAndKeepsTheTextWithConfirm() async throws {
        let rows = try await open()
        defer { rows.close() }

        try await typeAndLeave(rows)

        #expect(rows.asked == 0)
        #expect(rows.sent == ["/Volumes/Backups"])
        #expect(rows.settings.drafts["backup_path"] == "/Volumes/Backups")
        #expect(rows.shows(Words.failureConfirmationNeededKeepingDraft.string))
        #expect(rows.shows(Words.actionConfirm.string))
    }

    @Test func returnInTheFieldAsksAndSendsTheTextAgain() async throws {
        let rows = try await open()
        defer { rows.close() }
        try await typeAndLeave(rows)

        try await rows.focus(rows.fields[0])
        try await rows.pressReturn()
        try await settle(rows.window) { rows.settings.drafts["backup_path"] == nil }

        #expect(rows.asked == 1)
        #expect(rows.sent == Array(repeating: "/Volumes/Backups", count: 3))
        #expect(!rows.shows(Words.actionConfirm.string))
    }

    @Test func confirmUnderTheRowAsksAndSendsTheTextAgain() async throws {
        let rows = try await open()
        defer { rows.close() }
        try await typeAndLeave(rows)

        try rows.press(Words.actionConfirm.string)
        try await settle(rows.window) { rows.settings.drafts["backup_path"] == nil }

        #expect(rows.asked == 1)
        #expect(rows.sent == Array(repeating: "/Volumes/Backups", count: 3))
        #expect(!rows.shows(Words.failureConfirmationNeededKeepingDraft.string))
    }
}
