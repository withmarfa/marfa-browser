import SwiftUI

/// One action in the selection bar.
public struct SelectionAction: Identifiable {
    /// The action's name, which is its word, its tip and its identity in the bar.
    public var name: Words
    /// The action's icon.
    public var symbol: Symbol
    /// Whether the action carries its word on a filled capsule, which at most one action in a bar does.
    public var showsWord: Bool
    /// Whether the action is the bin or deleting, drawn red with no word.
    public var isDestructive: Bool
    /// What the action does to the selected items.
    public var action: @MainActor () -> Void

    public var id: Words { name }

    public init(
        _ name: Words, symbol: Symbol, showsWord: Bool = false, isDestructive: Bool = false,
        action: @escaping @MainActor () -> Void
    ) {
        self.name = name
        self.symbol = symbol
        self.showsWord = showsWord
        self.isDestructive = isDestructive
        self.action = action
    }
}

/// The bottom bar while several items are selected: how many, the actions, and Deselect All.
///
/// It does not fold. One action may carry its word, which stays while the bar fits its page and then becomes its
/// icon. The bar grows only by the count.
public struct SelectionBar: View {
    private let count: Int
    private let actions: [SelectionAction]
    private let onDeselect: @MainActor () -> Void

    public init(count: Int, actions: [SelectionAction], onDeselect: @escaping @MainActor () -> Void) {
        self.count = count
        self.actions = actions
        self.onDeselect = onDeselect
    }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            bar(showsWords: true)
            bar(showsWords: false)
        }
    }

    private func bar(showsWords: Bool) -> some View {
        BottomBar {
            Text(Words.itemsSelected(count))
                .fontWeight(.semibold)
                .padding(.leading, Spacing.step12)
                .padding(.trailing, Spacing.step6)
            BarRule()
            ForEach(actions) { action in
                if action.showsWord && showsWords {
                    BarWordButton(
                        action.name, symbol: action.symbol, isDestructive: action.isDestructive,
                        action: action.action
                    )
                    .padding(.trailing, Spacing.step4)
                } else {
                    BarButton(
                        action.symbol, action.name, role: action.isDestructive ? .destructive : .plain,
                        action: action.action)
                }
            }
            BarRule()
            BarButton(.close, .deselectAll, iconSize: IconSize.selectionClose, action: onDeselect)
        }
    }
}

#if DEBUG
struct SelectionBarGallery: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step24) {
            SelectionBar(
                count: 3,
                actions: [
                    SelectionAction(.moveToLibrary, symbol: .library, showsWord: true) {},
                    SelectionAction(.addTagCommand, symbol: .tag) {},
                    SelectionAction(.addToCollection, symbol: .collection) {},
                    SelectionAction(.archive, symbol: .archive) {},
                    SelectionAction(.moveToBin, symbol: .bin, isDestructive: true) {},
                ],
                onDeselect: {})
            SelectionBar(
                count: 4812,
                actions: [
                    SelectionAction(.moveToFeed, symbol: .feed, showsWord: true) {},
                    SelectionAction(.moveToBin, symbol: .bin, isDestructive: true) {},
                ],
                onDeselect: {})
            SelectionBar(
                count: 1,
                actions: [
                    SelectionAction(.restore, symbol: .undo, showsWord: true) {},
                    SelectionAction(.delete, symbol: .bin, isDestructive: true) {},
                ],
                onDeselect: {})
            SelectionBar(
                count: 3,
                actions: [
                    SelectionAction(.moveToLibrary, symbol: .library, showsWord: true) {},
                    SelectionAction(.archive, symbol: .archive) {},
                    SelectionAction(.moveToBin, symbol: .bin, isDestructive: true) {},
                ],
                onDeselect: {}
            )
            .frame(width: 300, alignment: .leading)
        }
        .padding(Spacing.step32)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") {
    SelectionBarGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    SelectionBarGallery().preferredColorScheme(.dark)
}
#endif
