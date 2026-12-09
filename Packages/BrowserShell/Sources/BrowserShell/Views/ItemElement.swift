import SwiftUI

extension View {
    /// Makes an item's row or card one element for VoiceOver that opens the item, so every list shows items alike.
    ///
    /// The element has a named action that opens the item, and another that selects it where the list selects. Its actions
    /// are named, so the actions menu says what each does; the default action is not used, which that menu lists with no
    /// name. While the item is open or selected, its element says so, since the row's fill is the only other sign. The
    /// element says it as its value and not with the selected trait, because VoiceOver takes a list's selected element
    /// as where to land when it enters the list, and scrolls the list to it.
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

struct ItemElement: ViewModifier {
    let label: String
    let isSelected: Bool
    let isOpen: Bool
    let select: (@MainActor @Sendable () -> Void)?
    let open: @MainActor @Sendable () -> Void

    /// What VoiceOver reads after the label: whether the item is open, then whether it is selected.
    static func value(isOpen: Bool, isSelected: Bool) -> String {
        let says = [isOpen ? Words.rowIsOpen : nil, isSelected ? Words.rowIsSelected : nil]
        return says.compactMap { $0 }.joined(separator: ", ")
    }

    @ViewBuilder func body(content: Content) -> some View {
        let element =
            content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(Self.value(isOpen: isOpen, isSelected: isSelected))
            .accessibilityAddTraits(.isButton)
            // The default action, VO-Space, opens the item, as Return and a double-click do.
            .accessibilityAction(.default, open)
        if let select {
            element.accessibilityAction(named: Words.selectRow, select)
        } else {
            element
        }
    }
}
