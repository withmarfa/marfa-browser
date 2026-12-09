import BrowserCore
import SwiftUI
import WebKit

/// The page's web view, which takes no keyboard, click or drop once it is locked.
final class EditorWebKitView: WKWebView, TypingSurface {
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

    // MARK: The pointer over what floats on the text

    /// Whether another view of the window is in front of the web view at `point`, in the window's coordinates.
    ///
    /// The formatting bar, a notice and the floating panel are drawn over the text.
    func isCovered(at point: NSPoint) -> Bool {
        guard window?.contentView != nil else { return false }
        guard let front = frontView(at: point) else { return true }
        return !(front === self || front.isDescendant(of: self))
    }

    /// The view of the window that a click at `point` would reach.
    private func frontView(at point: NSPoint) -> NSView? {
        guard let content = window?.contentView else { return nil }
        return content.hitTest(content.superview?.convert(point, from: nil) ?? point)
    }

    /// Keeps a move over a part that floats on the text from WebKit.
    ///
    /// A tracking area takes every move inside it, whatever is drawn in front, and WebKit sets the pointer for the
    /// text under it on each one, so the I-beam would show over a button that floats on the text.
    override func mouseMoved(with event: NSEvent) {
        guard isCovered(at: event.locationInWindow) else { return super.mouseMoved(with: event) }
        restoreArrow(at: event.locationInWindow)
    }

    override func mouseEntered(with event: NSEvent) {
        guard isCovered(at: event.locationInWindow) else { return super.mouseEntered(with: event) }
        restoreArrow(at: event.locationInWindow)
    }

    /// Puts the arrow back over a part that draws no pointer of its own.
    ///
    /// WebKit answers the last move it was given after the pointer has gone on, so its I-beam can arrive late. An
    /// AppKit control in front, such as a text field in the panel, keeps the pointer it sets.
    private func restoreArrow(at point: NSPoint) {
        let front = frontView(at: point)
        if front is NSControl || front is NSText { return }
        if NSCursor.current !== NSCursor.arrow { NSCursor.arrow.set() }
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
