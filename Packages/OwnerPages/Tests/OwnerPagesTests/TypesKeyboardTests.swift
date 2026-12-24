import AppKit
import BrowserCore
import Marfa
import SwiftUI
import TestSupport
import Testing

@testable import OwnerPages

/// The list of types in a real window that is made but never shown, holding the keyboard as it does back from a type's
/// page: the arrows move through it and show or hide subtypes, and Return or Space opens the type the keyboard is on.
///
/// The list holds File, its subtype Image, and Note, in that order.
@MainActor @Suite(.serialized, .timeLimit(.minutes(1)))
struct TypesKeyboardTests {
    @MainActor private struct Page {
        let window: NSWindow
        let server: ScriptedMarfa

        func close() {
            window.close()
            server.stop()
        }

        /// The words the page shows, each as one element of its accessibility tree.
        var words: [String] {
            var found: [String] = []
            func walk(_ element: Any) {
                guard let object = element as? NSObject else { return }
                for key in ["accessibilityLabel", "accessibilityTitle", "accessibilityValue"]
                where object.responds(to: NSSelectorFromString(key)) {
                    if let text = object.value(forKey: key) as? String, !text.isEmpty { found.append(text) }
                }
                for child in (element as? NSAccessibilityProtocol)?.accessibilityChildren() ?? [] { walk(child) }
            }
            walk(window.contentView as Any)
            return found
        }

        /// Whether the page shows a type: as its own page's title, or as a row, which reads its title first.
        func shows(_ title: String) -> Bool {
            words.contains { $0 == title || $0.hasPrefix(title + ",") }
        }

        func press(_ characters: String, code: UInt16) async throws {
            pass(window)
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                let event = try #require(
                    NSEvent.keyEvent(
                        with: type, location: .zero, modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                        context: nil, characters: characters, charactersIgnoringModifiers: characters,
                        isARepeat: false, keyCode: code))
                window.sendEvent(event)
            }
            try await settle(window)
        }

        func up() async throws { try await press(Self.arrow(NSUpArrowFunctionKey), code: 126) }
        func down() async throws { try await press(Self.arrow(NSDownArrowFunctionKey), code: 125) }
        func left() async throws { try await press(Self.arrow(NSLeftArrowFunctionKey), code: 123) }
        func right() async throws { try await press(Self.arrow(NSRightArrowFunctionKey), code: 124) }

        private static func arrow(_ key: Int) -> String {
            String(UnicodeScalar(UInt16(key)).map(Character.init) ?? " ")
        }
    }

    private func open(keyboardOn: String) async throws -> Page {
        let app = NSApplication.shared
        app.setValue(true, forKey: "accessibilityEnhancedUserInterface")
        app.setValue(true, forKey: "accessibilityEnabled")
        let server = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        let types = [
            ItemType(id: "core.note", label: "Note", plural: "Notes", origin: .platform),
            ItemType(id: "core.file", label: "File", plural: "Files", origin: .platform),
            ItemType(id: "core.file.image", label: "Image", plural: "Images", parent: "core.file", origin: .platform),
        ]
        let surface = OwnerSurface(
            server: try server.server(), held: [.instanceRead], scopes: nil,
            instanceID: "01a1011b-b5e5-7be6-8f3b-77492475b5a4", clientID: nil,
            instanceHost: "mine.test.marfa.so", unsaved: nil, navigation: NavigationHub(),
            sync: RenderSync(state: .connected), types: { types }, heldTypes: { [] }, typeCounts: { _ in [:] },
            tags: { TagReading(tags: [], completeness: .complete) }, itemTitles: { _ in [:] }, folders: NoFolders(),
            thisMacHost: FakeThisMacHost(), bridge: FakeBridge(), signOut: {}, signInAgain: { _ in })
        await surface.models.types.reload()
        let window = KeyWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: TypesPage(surface: surface, keyboardOn: keyboardOn))
        let page = Page(window: window, server: server)
        try await settle(window) { page.shows("Note") }
        return page
    }

    @Test func downAndReturnOpensTheSubtype() async throws {
        let page = try await open(keyboardOn: "core.file")
        defer { page.close() }

        try await page.down()
        try await page.press("\r", code: 36)

        #expect(page.shows("Image"))
        #expect(!page.shows("Note"))
    }

    @Test func upAndSpaceOpensTheTypeAbove() async throws {
        let page = try await open(keyboardOn: "core.note")
        defer { page.close() }

        try await page.up()
        try await page.press(" ", code: 49)

        #expect(page.shows("Image"))
        #expect(!page.shows("Note"))
    }

    @Test func leftHidesTheSubtypesAndRightShowsThemThenGoesToTheFirst() async throws {
        let page = try await open(keyboardOn: "core.file")
        defer { page.close() }

        try await page.left()
        #expect(!page.shows("Image"))

        try await page.right()
        #expect(page.shows("Image"))

        try await page.right()
        try await page.press("\r", code: 36)
        #expect(page.shows("Image"))
        #expect(!page.shows("File"))
    }
}

/// A window that is never shown but takes the keyboard, as the person's front window does.
final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}
