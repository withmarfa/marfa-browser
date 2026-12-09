import SwiftUI

extension View {
    /// Makes an item's row or card one element for VoiceOver that opens the item, so every list shows items alike.
    ///
    /// The element is a button whose default action opens the item, with a named action that selects it where the list
    /// selects. While the item is open, its element says so, since the row's fill is the only other sign.
    ///
    /// - Parameters:
    ///   - label: What VoiceOver reads: the item's name and the facts the row or card shows.
    ///   - isSelected: Whether the row or card is selected.
    ///   - isOpen: Whether this is the row or card of the open item.
    ///   - select: What the named Select action does, or `nil` where the row or card is not selected, as on Home.
    ///   - open: What opening the item does.
    func itemElement(
        label: String, isSelected: Bool = false, isOpen: Bool = false, select: (@MainActor @Sendable () -> Void)? = nil,
        open: @escaping @MainActor @Sendable () -> Void
    ) -> some View {
        modifier(ItemElement(label: label, isSelected: isSelected, isOpen: isOpen, select: select, open: open))
    }
}

private struct ItemElement: ViewModifier {
    let label: String
    let isSelected: Bool
    let isOpen: Bool
    let select: (@MainActor @Sendable () -> Void)?
    let open: @MainActor @Sendable () -> Void

    @ViewBuilder func body(content: Content) -> some View {
        let element =
            content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(isOpen ? Words.rowIsOpen : "")
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(.default, open)
        if let select {
            element.accessibilityAction(named: Words.selectRow, select)
        } else {
            element
        }
    }
}
