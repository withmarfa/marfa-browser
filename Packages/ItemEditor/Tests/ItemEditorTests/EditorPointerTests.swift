import AppKit
import BrowserCore
import SwiftUI
import Testing
import WebKit

@testable import ItemEditor

/// The web view knows where a part floats over it, so it leaves the pointer alone there.
///
/// It is checked in a window that is never shown.
@MainActor
struct EditorPointerTests {
    private struct Web: NSViewRepresentable {
        let view: EditorWebKitView
        func makeNSView(context: Context) -> EditorWebKitView { view }
        func updateNSView(_ view: EditorWebKitView, context: Context) {}
    }

    /// The web view filling a window 400 by 300, with a button 120 by 40 floating at the middle of its foot.
    private func window(with web: EditorWebKitView) -> NSWindow {
        let host = NSHostingView(
            rootView: Web(view: web)
                .overlay(alignment: .bottom) {
                    Button(action: {}) { Color.red.frame(width: 120, height: 40) }
                        .buttonStyle(.plain)
                }
                .frame(width: 400, height: 300))
        host.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        return window
    }

    @Test func aPartThatFloatsOverTheTextCoversTheWebViewOnlyWhereItIsDrawn() {
        let web = EditorWebKitView(frame: .zero, configuration: WKWebViewConfiguration())
        let window = window(with: web)
        #expect(web.window === window)

        // A window's points count up from its foot.
        #expect(web.isCovered(at: NSPoint(x: 200, y: 20)), "The button is in front at the middle of the foot.")
        #expect(!web.isCovered(at: NSPoint(x: 200, y: 200)), "Nothing is in front of the text.")
        #expect(!web.isCovered(at: NSPoint(x: 30, y: 20)), "Nothing is in front beside the button.")
    }

    @Test func theEditorsWebViewIsWhereTheKeyboardTypes() {
        let web = EditorWebKitView(frame: .zero, configuration: WKWebViewConfiguration())
        #expect((web as AnyObject) is TypingSurface, "Edit > Undo is the page's own while it holds the keyboard.")
    }

    @Test func aWebViewInNoWindowIsNotCovered() {
        let frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        let web = EditorWebKitView(frame: frame, configuration: WKWebViewConfiguration())
        #expect(!web.isCovered(at: NSPoint(x: 200, y: 20)))
    }
}
