import AppKit
import BrowserCore
import BrowserDesign
import SwiftUI
import Testing

@testable import BrowserShell

extension RealWindowTests {
    /// The panel's content in a real window that is made but never shown: the keyboard is in the part's field from the
    /// first pass, so nothing typed straight after the shortcut is lost.
    @MainActor @Suite(.serialized) struct AnywherePanelWindowTests {
        private func makeWindow(_ shell: ShellModel) -> NSWindow {
            let window = PanelKeyWindow(
                contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.borderless], backing: .buffered,
                defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: AnywherePanelRoot(shell: shell))
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
            return window
        }

        private func settle(_ window: NSWindow) async throws {
            for _ in 0..<5 {
                window.layoutIfNeeded()
                window.displayIfNeeded()
                try await Task.sleep(for: .milliseconds(20))
            }
        }

        private func placeholderWithKeyboard(in window: NSWindow) -> String? {
            let responder = window.firstResponder
            let field = (responder as? NSTextField) ?? ((responder as? NSTextView)?.delegate as? NSTextField)
            return field.map { $0.placeholderAttributedString?.string ?? $0.placeholderString ?? "" }
        }

        @Test func thePalettesFieldHasTheKeyboard() async throws {
            let rig = Rig(place: .home)
            let panel = AnywherePanel(
                services: rig.model.services, backend: rig.backend, setAside: rig.model.setAside,
                host: SilentHost(), defaults: rig.defaults, bringForward: {})
            panel.showSearch()
            let window = makeWindow(panel.shell)
            try await settle(window)
            #expect(placeholderWithKeyboard(in: window) == String(localized: DesignWords.searchItemsPrompt.text))
            window.close()
        }

        @Test func quickAddsTitleHasTheKeyboard() async throws {
            let rig = Rig(place: .home)
            rig.backend.typeList = [TypeEntry(id: "core.note", label: "Note", plural: "Notes")]
            let panel = AnywherePanel(
                services: rig.model.services, backend: rig.backend, setAside: rig.model.setAside,
                host: SilentHost(), defaults: rig.defaults, bringForward: {})
            await panel.showQuickAdd()
            let window = makeWindow(panel.shell)
            try await settle(window)
            #expect(placeholderWithKeyboard(in: window) == Words.quickAddPlaceholder("Note"))
            // The view appeared, so Quick Add reads its form and registers once words are typed.
            let quick = try #require(panel.shell.quickAdd)
            try await reach { quick.form != nil }
            window.close()
        }
    }
}

@MainActor
private final class SilentHost: FloatingPanelHosting {
    func show(_ root: AnyView, escape: @escaping @MainActor () -> Void, leave: @escaping @MainActor () -> Void) {}
    func close(returningKeyboard: Bool) {}
}

private final class PanelKeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}
