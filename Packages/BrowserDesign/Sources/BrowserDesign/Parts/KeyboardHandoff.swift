import AppKit
import SwiftUI

extension View {
    /// Gives this text field the keyboard whenever `isOn` is true, from the update that turns it on.
    ///
    /// SwiftUI drops a `FocusState` change that moves the keyboard from one text field to another, and `defaultFocus`
    /// does nothing for a field that joins a window after the window chose its focus, so a field that must have the
    /// keyboard as it appears asks AppKit directly. The field is the text field under this view.
    ///
    /// - Parameter showsCaret: Whether the field shows its caret while it has the keyboard. A field that holds the
    ///   keyboard for something else that is chosen, such as a token, shows none.
    func takesKeyboard(_ isOn: Bool, showsCaret: Bool = true) -> some View {
        background(KeyboardHandoff(isOn: isOn, showsCaret: showsCaret, request: nil, selectsText: false))
    }

    /// Gives this text field the keyboard once for each new `request`, from the update that makes it, and leaves it
    /// wherever the person moves it afterwards.
    ///
    /// A page with several fields asks for one at a time: give each field the request while it is the one asked for,
    /// and `nil` otherwise, and make a new request to ask for the same field again. The field is the text field under
    /// this view, as in ``takesKeyboard(_:showsCaret:)``.
    ///
    /// - Parameter selectsText: Whether the field's text is selected as it takes the keyboard, so the next key replaces
    ///   it, as a find field's is. Otherwise the caret goes to the end of the text.
    public func takesKeyboard(once request: Int?, selectsText: Bool = false) -> some View {
        // Over the field, so it is laid out after a field that joins the window with it.
        overlay(KeyboardHandoff(isOn: request != nil, showsCaret: true, request: request, selectsText: selectsText))
    }
}

private struct KeyboardHandoff: NSViewRepresentable {
    let isOn: Bool
    let showsCaret: Bool
    let request: Int?
    let selectsText: Bool

    func makeNSView(context: Context) -> Anchor { Anchor() }

    func updateNSView(_ anchor: Anchor, context: Context) {
        anchor.isOn = isOn
        anchor.showsCaret = showsCaret
        anchor.request = request
        anchor.selectsText = selectsText
        anchor.take()
    }

    /// Sits behind the field, takes no clicks, and finds the field as the text field drawn over its middle.
    final class Anchor: NSView {
        var isOn = false
        var showsCaret = true
        /// The request to answer once, or `nil` for a field that holds the keyboard for as long as `isOn`.
        var request: Int?
        var selectsText = false
        /// The last request the field took the keyboard for.
        private var answered: Int?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow == nil { restoreCaret() }
            super.viewWillMove(toWindow: newWindow)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            take()
        }

        override func layout() {
            super.layout()
            take()
        }

        // AppKit draws before it takes the next event, so a key pressed as the field appears reaches it.
        override func viewWillDraw() {
            super.viewWillDraw()
            take()
        }

        /// The field found last, so a draw while the field holds the keyboard does not search the window again.
        private weak var found: NSTextField?

        /// The window's field editor while this view hides its caret, and the caret's colour before.
        private var caretHidden: (editor: NSTextView, color: NSColor)?

        func take() {
            defer { keepCaret() }
            guard isOn, let window else { return }
            if let request, request == answered { return }
            // A request is answered once the field is seen holding the keyboard at a later pass, since the update that
            // gives it the keyboard can still move the keyboard on.
            if let found, found.window === window, Self.holdsKeyboard(found, in: window) {
                answered = request
                return
            }
            guard let field = field(in: window), !Self.holdsKeyboard(field, in: window) else { return }
            found = field
            // AppKit selects a field's text as it takes the keyboard; the next key would replace the words typed.
            if window.makeFirstResponder(field), !selectsText, let editor = field.currentEditor() {
                editor.selectedRange = NSRange(location: (editor.string as NSString).length, length: 0)
            }
        }

        /// Hides the caret while the field holds the keyboard and shows none, and gives it back otherwise.
        ///
        /// A window's fields share one editor, so its colour is always given back as it was.
        private func keepCaret() {
            guard isOn, !showsCaret, let window, let found, Self.holdsKeyboard(found, in: window),
                let editor = found.currentEditor() as? NSTextView
            else {
                restoreCaret()
                return
            }
            if let caretHidden, caretHidden.editor === editor { return }
            restoreCaret()
            caretHidden = (editor, editor.insertionPointColor)
            editor.insertionPointColor = .clear
        }

        private func restoreCaret() {
            guard let caretHidden else { return }
            self.caretHidden = nil
            caretHidden.editor.insertionPointColor = caretHidden.color
        }

        static func holdsKeyboard(_ field: NSTextField, in window: NSWindow) -> Bool {
            guard let responder = window.firstResponder else { return false }
            return responder === field || (field.currentEditor().map { $0 === responder } ?? false)
        }

        private func field(in window: NSWindow) -> NSTextField? {
            guard let root = window.contentView, !bounds.isEmpty else { return nil }
            let frame = convert(bounds, to: nil)
            let middle = NSPoint(x: frame.midX, y: frame.midY)
            return Self.fields(in: root)
                .filter { $0.isEditable && $0.convert($0.bounds, to: nil).contains(middle) }
                .max {
                    $0.convert($0.bounds, to: nil).intersection(frame).area
                        < $1.convert($1.bounds, to: nil).intersection(frame).area
                }
        }

        private static func fields(in view: NSView) -> [NSTextField] {
            if let field = view as? NSTextField { return [field] }
            return view.subviews.flatMap(fields(in:))
        }
    }
}

extension CGRect {
    fileprivate var area: CGFloat { isNull ? 0 : width * height }
}
