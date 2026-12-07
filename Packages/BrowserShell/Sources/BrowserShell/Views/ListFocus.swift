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

extension View {
    /// Focuses this view when it appears, unless something else in its window already holds focus.
    func takesFocusWhenFree(_ focus: FocusState<Bool>.Binding) -> some View {
        modifier(TakesFocusWhenFree(focus: focus))
    }
}

private struct TakesFocusWhenFree: ViewModifier {
    var focus: FocusState<Bool>.Binding
    @State private var probe = WindowProbe.View()

    func body(content: Content) -> some View {
        content
            .background(WindowProbe(view: probe))
            .onAppear {
                // The probe joins the window after this view appears, so ask one turn later.
                Task { @MainActor in
                    let window = probe.window
                    if ListFocus.mayTake(from: window?.firstResponder, in: window) { focus.wrappedValue = true }
                }
            }
    }
}

/// Reaches the window the view it sits behind is in.
private struct WindowProbe: NSViewRepresentable {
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
