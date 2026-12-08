import SwiftUI

/// One action in the selection bar: a command, which gives its word, its symbol and its role.
public struct SelectionAction: Identifiable {
    /// The action's command.
    public var command: Command
    /// Whether the action carries its word, on a grey rounded rectangle.
    ///
    /// At most one action in a bar does. A destructive action never does: it is its symbol alone.
    public var showsWord: Bool
    /// What the action does to the selected items.
    public var action: @MainActor () -> Void

    public var id: Command { command }

    public init(_ command: Command, showsWord: Bool = false, action: @escaping @MainActor () -> Void) {
        self.command = command
        self.showsWord = showsWord && !command.isDestructive
        self.action = action
    }
}

/// The bottom bar while several items are selected: how many, the actions, and Deselect All.
///
/// It does not fold. One action may carry its word, which stays while the bar fits its page and then becomes its
/// icon. In a narrow page the count shortens to "3 Selected", and then the actions after the first move into a menu.
/// The bar grows only by the count. While it fades out the count stays what it was, so it never reads 0.
public struct SelectionBar: View {
    private let count: Int
    private let actions: [SelectionAction]
    private let onDeselect: @MainActor () -> Void
    @State private var lastCount: Int

    public init(count: Int, actions: [SelectionAction], onDeselect: @escaping @MainActor () -> Void) {
        self.count = count
        self.actions = actions
        self.onDeselect = onDeselect
        _lastCount = State(initialValue: count)
    }

    private var shownCount: Int { count > 0 ? count : lastCount }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            bar(showsWords: true, isCompact: false, folds: false)
            bar(showsWords: false, isCompact: false, folds: false)
            bar(showsWords: false, isCompact: true, folds: false)
            bar(showsWords: false, isCompact: true, folds: true)
        }
        .onChange(of: count) { _, new in
            if new > 0 { lastCount = new }
        }
    }

    private func bar(showsWords: Bool, isCompact: Bool, folds: Bool) -> some View {
        BottomBar {
            Text(isCompact ? Words.selectedCount(shownCount) : Words.itemsSelected(shownCount))
                .fontWeight(.semibold)
                .padding(.leading, Spacing.step12)
                .padding(.trailing, Spacing.step6)
            BarRule()
            ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                if folds && index > 0 {
                    EmptyView()
                } else if action.showsWord && showsWords {
                    BarWordButton(action.command.words, symbol: action.command.symbol, action: action.action)
                        .padding(.trailing, Spacing.step4)
                } else {
                    BarButton(action.command, action: action.action)
                }
            }
            if folds && actions.count > 1 {
                BarMore {
                    ForEach(actions.dropFirst()) { action in
                        Button(role: action.command.role, action: action.action) {
                            Label(action.command.words, symbol: action.command.symbol)
                        }
                    }
                }
            }
            BarRule(trailing: 0)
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
                    SelectionAction(.moveToLibrary, showsWord: true) {},
                    SelectionAction(.addTag) {},
                    SelectionAction(.addToCollection) {},
                    SelectionAction(.archive) {},
                    SelectionAction(.moveToBin) {},
                ],
                onDeselect: {})
            SelectionBar(
                count: 4812,
                actions: [
                    SelectionAction(.moveToFeed, showsWord: true) {},
                    SelectionAction(.moveToBin) {},
                ],
                onDeselect: {})
            SelectionBar(
                count: 1,
                actions: [
                    SelectionAction(.restore, showsWord: true) {},
                    SelectionAction(.delete) {},
                ],
                onDeselect: {})
            SelectionBar(
                count: 3,
                actions: [
                    SelectionAction(.moveToLibrary, showsWord: true) {},
                    SelectionAction(.archive) {},
                    SelectionAction(.moveToBin) {},
                ],
                onDeselect: {}
            )
            .frame(width: 300, alignment: .leading)
            SelectionBar(
                count: 3,
                actions: [
                    SelectionAction(.moveToLibrary, showsWord: true) {},
                    SelectionAction(.addTag) {},
                    SelectionAction(.archive) {},
                    SelectionAction(.moveToBin) {},
                ],
                onDeselect: {}
            )
            .frame(width: 230, alignment: .leading)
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
