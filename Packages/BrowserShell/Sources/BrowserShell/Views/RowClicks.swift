import AppKit
import SwiftUI

/// What a click on a row or card in a list does, read from the click's own event.
enum RowClick: Equatable {
    /// Selects the item, as the Mac's lists do on mouse-down: Command toggles it and Shift extends the selection.
    case select(command: Bool, shift: Bool)
    case open

    init(clickCount: Int, modifiers: NSEvent.ModifierFlags) {
        self =
            clickCount >= 2 ? .open : .select(command: modifiers.contains(.command), shift: modifiers.contains(.shift))
    }
}

extension View {
    /// Makes a row or card of a list answer a click as the Mac's lists do.
    ///
    /// With `select`, a click selects on mouse-down and a double-click opens. With none, a click opens, as on Home.
    /// One gesture reads the click count and the modifier keys from the same event, so a single click is never held
    /// back to see whether a second follows.
    ///
    /// `released` is told when the mouse comes up having moved only a click's distance, for a press that waits to see
    /// whether it was a drag.
    func clicks(
        select: (@MainActor (_ command: Bool, _ shift: Bool) -> Void)?, released: (@MainActor () -> Void)? = nil,
        open: @escaping @MainActor () -> Void
    ) -> some View {
        modifier(Clicks(select: select, released: released, open: open))
    }
}

private struct Clicks: ViewModifier {
    /// How far the mouse may move between going down and coming up and still be a click.
    private static let slop: CGFloat = 4

    let select: (@MainActor (Bool, Bool) -> Void)?
    let released: (@MainActor () -> Void)?
    let open: @MainActor () -> Void
    @State private var lastPress: TimeInterval?

    @ViewBuilder func body(content: Content) -> some View {
        if let select {
            content
                .contentShape(.rect)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0).onChanged { _ in
                        guard let event = NSApp.currentEvent, event.type == .leftMouseDown,
                            event.timestamp != lastPress
                        else { return }
                        lastPress = event.timestamp
                        switch RowClick(clickCount: event.clickCount, modifiers: event.modifierFlags) {
                        case .select(let command, let shift): select(command, shift)
                        case .open: open()
                        }
                    }
                    .onEnded { value in
                        if hypot(value.translation.width, value.translation.height) <= Self.slop { released?() }
                    })
        } else {
            content
                .contentShape(.rect)
                .onTapGesture(perform: open)
        }
    }
}
