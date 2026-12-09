import SwiftUI

/// An item's own bar, ``PartSize/bar`` high at the top of its page: what it is at the left and its own commands at the right.
///
/// It is 12 in at each side. At the left are the type's icon and, 8 after it, the type's name in the quiet gray; a
/// file shows its file name instead, cut with an ellipsis before the buttons, which never move. An archived item has
/// Archived after its type, as a ``TierLabel`` in an outline, 8 after the name. At the right, 4
/// apart, are Favourite (a star, filled and gold for a favourite), More (the Mac's menu), Show or Hide Panel, and,
/// when the item is open beside the list, Close. The bar shows no title while the title is on the page. Once the page
/// has scrolled its heading out of view, the title follows the type's name after a small chevron, as the last part
/// of a ``PageCrumb`` does, and is cut with an ellipsis before the buttons. It comes and goes on the window's motion.
public struct ItemBar<Lead: View, MoreMenu: View>: View {
    private let name: Text
    private let scrolledTitle: String?
    private let isArchived: Bool
    private let isFavourite: Bool
    private let panelIsShown: Bool
    private let onFavourite: (@MainActor () -> Void)?
    private let onPanel: @MainActor () -> Void
    private let onClose: (@MainActor () -> Void)?
    private let lead: Lead
    private let menu: MoreMenu
    private let making: Making?

    /// What the bar of a new item, not made yet, offers in place of the item's own commands.
    private struct Making {
        let cancel: Text
        let add: Text
        let canAdd: Bool
        let canCancel: Bool
        let cancelsOnEscape: Bool
        let addHelp: Text?
        let onCancel: @MainActor () -> Void
        let onAdd: @MainActor () -> Void
        let onUnavailable: (@MainActor () -> Void)?
    }

    /// Creates an item's bar.
    ///
    /// - Parameters:
    ///   - name: The type's name, or a file's name. An item with no type's name takes ``Words/file``.
    ///   - scrolledTitle: The item's title while its heading is scrolled out of the page's view, from
    ///     `readsScrolledItemTitle(into:)`, or `nil` while the page shows it. A bar that names a file takes `nil`.
    ///   - archived: Whether the item is archived, which shows Archived as a tier after the type.
    ///   - isFavourite: Whether the item is a favourite.
    ///   - panelIsShown: Whether the panel is shown.
    ///   - onFavourite: Adds the item to the favourites, or removes it. With `nil`, there is no star, for a page
    ///     that cannot tell whether the item is a favourite.
    ///   - onPanel: Shows or hides the panel.
    ///   - onClose: Closes the item, which only an item open beside the list has. With `nil`, there is no Close.
    ///   - lead: The type's icon, 16 square.
    ///   - menu: The items of the More menu.
    public init(
        name: Text, scrolledTitle: String? = nil, archived: Bool = false, isFavourite: Bool, panelIsShown: Bool,
        onFavourite: (@MainActor () -> Void)?, onPanel: @escaping @MainActor () -> Void,
        onClose: (@MainActor () -> Void)? = nil,
        @ViewBuilder lead: () -> Lead, @ViewBuilder menu: () -> MoreMenu
    ) {
        self.name = name
        self.scrolledTitle = scrolledTitle.flatMap { $0.isEmpty ? nil : $0 }
        self.isArchived = archived
        self.isFavourite = isFavourite
        self.panelIsShown = panelIsShown
        self.onFavourite = onFavourite
        self.onPanel = onPanel
        self.onClose = onClose
        self.lead = lead()
        self.menu = menu()
        making = nil
    }

    public var body: some View {
        if let making {
            newItemBar(making)
        } else {
            itemBar
        }
    }

    private func newItemBar(_ making: Making) -> some View {
        HStack(spacing: Spacing.step4) {
            HStack(spacing: Spacing.step8) {
                lead.scaledFrame(width: PartSize.icon, height: PartSize.icon)
                name
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(DesignColor.textSecondary)
            }
            Spacer(minLength: Spacing.step8)
            IconButton(.info, panelIsShown ? .hidePanel : .showPanel, isOn: panelIsShown, action: onPanel)
            HStack(spacing: Spacing.step6) {
                CommandButton(isSmall: true, minimumWidth: 0, action: making.onCancel) { making.cancel }
                    .keyboardShortcut(making.cancelsOnEscape ? .cancelAction : nil)
                    .disabled(!making.canCancel)
                CommandButton(.main, isSmall: true, minimumWidth: 0, action: making.onAdd) { making.add }
                    .keyboardShortcut(making.canAdd ? Self.add : nil)
                    .disabled(!making.canAdd)
                    .help(making.canAdd ? Text(verbatim: "") : making.addHelp ?? Text(verbatim: ""))
                    .background {
                        // A dimmed button takes no shortcut, so ⌘↩ reaches what is missing through a button not drawn.
                        if !making.canAdd, let onUnavailable = making.onUnavailable {
                            Button(action: onUnavailable) { EmptyView() }
                                .keyboardShortcut(Self.add)
                                .buttonStyle(.plain)
                                .opacity(0)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
            }
            .padding(.leading, Spacing.step4)
        }
        .textStyle(.body)
        .padding(.horizontal, Spacing.textEdge)
        .scaledFrame(height: PartSize.bar)
    }

    private static var add: KeyboardShortcut { KeyboardShortcut(.return, modifiers: .command) }

    private var itemBar: some View {
        HStack(spacing: Spacing.step4) {
            HStack(spacing: Spacing.step8) {
                lead.scaledFrame(width: PartSize.icon, height: PartSize.icon)
                HStack(spacing: Spacing.step6) {
                    name
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundStyle(DesignColor.textSecondary)
                        .layoutPriority(1)
                    if let scrolledTitle {
                        SymbolIcon(.forward, size: IconSize.crumbChevron)
                            .foregroundStyle(DesignColor.textTertiary)
                            .transition(.opacity)
                            .accessibilityHidden(true)
                        Text(verbatim: scrolledTitle)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .foregroundStyle(DesignColor.text)
                            .transition(.opacity)
                    }
                }
                .motion(value: scrolledTitle != nil)
                if isArchived {
                    TierLabel(Text(Words.archived), style: .outline).fixedSize()
                }
            }
            Spacer(minLength: Spacing.step8)
            if let onFavourite {
                IconButton(
                    isFavourite ? .starFilled : .star, isFavourite ? .removeFromFavourites : .addToFavourites,
                    tint: isFavourite ? .star : .quiet, action: onFavourite)
            }
            IconMenu(.more, .more) { menu }
            IconButton(.info, panelIsShown ? .hidePanel : .showPanel, isOn: panelIsShown, action: onPanel)
            if let onClose {
                IconButton(.close, .close, iconSize: 12, action: onClose)
            }
        }
        .textStyle(.body)
        .padding(.horizontal, Spacing.textEdge)
        .scaledFrame(height: PartSize.bar)
    }
}

extension ItemBar where MoreMenu == EmptyView {
    /// Creates the bar of a new item, not made yet: the type's icon and what is being made, then Info, Cancel and Add.
    ///
    /// Add is dimmed until the item can be made, and its tip then says why, such as Species is required. Esc runs
    /// Cancel and ⌘↩ runs Add, or `onUnavailable` while Add is dimmed.
    ///
    /// - Parameters:
    ///   - name: What is being made, such as New Plant.
    ///   - panelIsShown: Whether the panel is shown.
    ///   - onPanel: Shows or hides the panel.
    ///   - cancel: Cancel.
    ///   - add: Add.
    ///   - canAdd: Whether the item can be made.
    ///   - canCancel: Whether Cancel is available. It is dimmed while the item is being made, which Cancel can't stop.
    ///   - cancelsOnEscape: Whether Esc runs Cancel. Pass `false` while a field holds the keyboard, so Esc reaches the
    ///     field first.
    ///   - addHelp: Why it cannot, as Add's tip.
    ///   - onCancel: Leaves the new item.
    ///   - onAdd: Makes the item.
    ///   - onUnavailable: What ⌘↩ does while Add is dimmed, such as moving to the first empty required field.
    ///   - lead: The type's icon, 16 square.
    public init(
        new name: Text, panelIsShown: Bool, onPanel: @escaping @MainActor () -> Void, cancel: Text, add: Text,
        canAdd: Bool, canCancel: Bool = true, cancelsOnEscape: Bool = true, addHelp: Text?,
        onCancel: @escaping @MainActor () -> Void,
        onAdd: @escaping @MainActor () -> Void, onUnavailable: (@MainActor () -> Void)? = nil,
        @ViewBuilder lead: () -> Lead
    ) {
        self.name = name
        scrolledTitle = nil
        isArchived = false
        isFavourite = false
        self.panelIsShown = panelIsShown
        onFavourite = nil
        self.onPanel = onPanel
        onClose = nil
        self.lead = lead()
        menu = EmptyView()
        making = Making(
            cancel: cancel, add: add, canAdd: canAdd, canCancel: canCancel, cancelsOnEscape: cancelsOnEscape,
            addHelp: addHelp, onCancel: onCancel,
            onAdd: onAdd, onUnavailable: onUnavailable)
    }
}

#if DEBUG
struct ItemBarGallery: View {
    var body: some View {
        VStack(spacing: Spacing.step8) {
            bar(name: Text(verbatim: "Note"), isFavourite: false, panelIsShown: false, onClose: nil)
            bar(name: Text(verbatim: "Bookmark"), isFavourite: true, panelIsShown: true, onClose: nothing)
            bar(name: Text(Words.file), isFavourite: false, panelIsShown: true, onClose: nothing)
            bar(name: Text(verbatim: "Note"), archived: true, isFavourite: false, panelIsShown: false, onClose: nil)
            bar(
                name: Text(verbatim: "Note"), scrolledTitle: "Lisbon in May: what we decided", isFavourite: true,
                panelIsShown: false, onClose: nil)
            bar(
                name: Text(verbatim: "Bookmark"),
                scrolledTitle: "Sintra by train, the long way round with every stop written down", archived: true,
                isFavourite: false, panelIsShown: false, onClose: nothing
            )
            .frame(width: 420)
            bar(
                name: Text(verbatim: "Sintra by train, the long way round with every stop written down.pdf"),
                isFavourite: false, panelIsShown: false, onClose: nothing
            )
            .frame(width: 420)
            ItemBar(
                new: Text(verbatim: "New Plant"), panelIsShown: false, onPanel: nothing, cancel: Text(Words.cancel),
                add: Text(Words.add), canAdd: false, addHelp: Text(verbatim: "Species is required"),
                onCancel: nothing, onAdd: nothing
            ) {
                TypeIcon("lucide:sprout", family: .leaf)
            }
            ItemBar(
                new: Text(verbatim: "New Plant"), panelIsShown: true, onPanel: nothing, cancel: Text(Words.cancel),
                add: Text(Words.add), canAdd: true, addHelp: nil, onCancel: nothing, onAdd: nothing
            ) {
                TypeIcon("lucide:sprout", family: .leaf)
            }
        }
        .frame(width: 640)
        .padding(Spacing.step24)
        .background(DesignColor.sheet)
    }

    private func bar(
        name: Text, scrolledTitle: String? = nil, archived: Bool = false, isFavourite: Bool, panelIsShown: Bool,
        onClose: (@MainActor () -> Void)?
    ) -> some View {
        ItemBar(
            name: name, scrolledTitle: scrolledTitle, archived: archived, isFavourite: isFavourite,
            panelIsShown: panelIsShown, onFavourite: nothing, onPanel: nothing, onClose: onClose
        ) {
            TypeIcon("lucide:sticky-note", family: .gold)
        } menu: {
            Button(Words.copyLink.string, action: nothing)
        }
    }
}

#Preview("Light") {
    ItemBarGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    ItemBarGallery().preferredColorScheme(.dark)
}
#endif

/// The title of the item on a page, while the page has scrolled its heading out of view.
///
/// The page says it, and the item's bar above the page shows it.
public struct ScrolledItemTitleKey: PreferenceKey {
    public static let defaultValue: String? = nil

    public static func reduce(value: inout String?, nextValue: () -> String?) {
        value = value ?? nextValue()
    }
}

extension View {
    /// Says that this page has scrolled its item's heading out of view, so the item's bar shows `title`.
    ///
    /// With `nil`, the heading is in view. For a page that scrolls by itself, such as an item's text in its web view.
    public func scrolledItemTitle(_ title: String?) -> some View {
        preference(key: ScrolledItemTitleKey.self, value: title)
    }

    /// Marks this view as the item's heading on a page that scrolls, so the item's bar shows `title` while the
    /// heading is scrolled out of view.
    public func itemHeading(scrollsAwayAs title: String) -> some View {
        modifier(ScrollingItemHeading(title: title))
    }

    /// Keeps `title` as the title of the item on the page inside this view while its heading is scrolled out of
    /// view, and `nil` otherwise, for the ``ItemBar`` above the page.
    public func readsScrolledItemTitle(into title: Binding<String?>) -> some View {
        onPreferenceChange(ScrolledItemTitleKey.self) { value in title.wrappedValue = value }
    }
}

private struct ScrollingItemHeading: ViewModifier {
    let title: String
    @State private var isInView = true

    func body(content: Content) -> some View {
        content
            .onScrollVisibilityChange(threshold: 0.01) { isInView = $0 }
            .preference(key: ScrolledItemTitleKey.self, value: isInView ? nil : title)
    }
}
