import SwiftUI
import WebKit

/// The page's web view, which takes no keyboard, click or drop once it is locked.
final class EditorWebKitView: WKWebView {
    private(set) var locked = false

    /// Takes the page out of the person's reach while the editor saves before it goes.
    func lock() {
        locked = true
        if let window, let responder = window.firstResponder as? NSView,
            responder === self || responder.isDescendant(of: self)
        {
            window.makeFirstResponder(nil)
        }
        unregisterDraggedTypes()
    }

    override var acceptsFirstResponder: Bool { !locked && super.acceptsFirstResponder }

    override func becomeFirstResponder() -> Bool { !locked && super.becomeFirstResponder() }

    override func hitTest(_ point: NSPoint) -> NSView? { locked ? nil : super.hitTest(point) }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        !locked && super.performKeyEquivalent(with: event)
    }
}

/// Shows the controller's web view.
struct EditorWebView: NSViewRepresentable {
    let controller: EditorPageController

    func makeNSView(context: Context) -> NSView {
        controller.webView
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
