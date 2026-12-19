import AppKit
import SwiftUI

/// When a list takes the keyboard on its own.
@MainActor
enum ListFocus {
    /// Whether a list that appeared may take the keyboard: only when nothing in `window` holds it.
    ///
    /// A list rebuilt while the editor or a text field is focused must not take focus from it, because the list's keys
    /// (Delete among them) would then act on the open item.
    static func mayTake(from responder: NSResponder?, in window: NSWindow?) -> Bool {
        guard let responder else { return true }
        guard let window else { return false }
        return responder === window || responder === window.contentView
    }
}

/// What makes a list that is already on screen look again at whether it may take the keyboard.
// periphery:ignore - Equality compares each field, which tells SwiftUI when to run again.
struct ListFocusCue: Equatable {
    /// How many times the keyboard was given back to the list as the palette or Quick Add closed.
    var returns: Int
    /// Whether an item fills the page and hides the list.
    var isHidden: Bool
}

extension View {
    /// Focuses this view when it appears, and again when `cue` changes while it shows, unless something else in its
    /// window already holds focus.
    func takesFocusWhenFree(_ focus: FocusState<Bool>.Binding, cue: ListFocusCue) -> some View {
        modifier(TakesFocusWhenFree(focus: focus, cue: cue))
    }
}

private struct TakesFocusWhenFree: ViewModifier {
    var focus: FocusState<Bool>.Binding
    let cue: ListFocusCue
    @State private var probe = WindowProbe.View()

    func body(content: Content) -> some View {
        content
            .background(WindowProbe(view: probe))
            .onAppear { take() }
            .onChange(of: cue) { if !cue.isHidden { take() } }
    }

    private func take() {
        // The probe joins the window after this view appears, so ask one turn later.
        Task { @MainActor in
            let window = probe.window
            if ListFocus.mayTake(from: window?.firstResponder, in: window) { focus.wrappedValue = true }
        }
    }
}

extension View {
    /// Gives the window's keyboard to its page when this view appears, and again when `id` changes, if the window
    /// itself holds it.
    ///
    /// The menu bar reads the window's model from the page that holds the keyboard, so while the window holds it, the
    /// window's commands do nothing until a click in the page. A page with nothing of its own to focus, such as a
    /// table's, takes it here.
    func takesKeyboardWhenFree(id: some Equatable) -> some View {
        modifier(TakesKeyboardWhenFree(id: id))
    }
}

private struct TakesKeyboardWhenFree<ID: Equatable>: ViewModifier {
    let id: ID
    @State private var probe = WindowProbe.View()

    func body(content: Content) -> some View {
        content
            .background(WindowProbe(view: probe))
            .onChange(of: id, initial: true) {
                // The probe joins the window after this view appears, so ask one turn later.
                Task { @MainActor in
                    guard let window = probe.window, window.firstResponder == nil || window.firstResponder === window
                    else { return }
                    window.makeFirstResponder(window.contentView)
                }
            }
    }
}

/// Reaches the window the view it sits behind is in.
struct WindowProbe: NSViewRepresentable {
    final class View: NSView {}

    let view: View

    func makeNSView(context: Context) -> View { view }
    func updateNSView(_ nsView: View, context: Context) {}
}

/// Makes a card or row that opens on a click reachable with the Tab key (with Full Keyboard Access) and open on Return
/// or Space, with the system's focus ring.
struct OpensFromKeyboard: ViewModifier {
    let isOn: Bool
    let open: @MainActor () -> Void

    func body(content: Content) -> some View {
        content
            .focusable(isOn)
            .onKeyPress(keys: [.return, .space]) { _ in
                guard isOn else { return .ignored }
                open()
                return .handled
            }
    }
}
