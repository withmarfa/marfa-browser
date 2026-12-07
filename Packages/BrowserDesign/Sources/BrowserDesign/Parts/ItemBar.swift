import SwiftUI

/// An item's own bar, 48 high at the top of its page: what it is at the left and its own commands at the right.
///
/// It is 12 in at each side. At the left are the type's icon and, 8 after it, the type's name in the quiet gray; a
/// file shows its file name instead, cut with an ellipsis before the buttons, which never move. An archived item has
/// Archived after its type, as a ``TierLabel`` in an outline, 8 after the name. At the right, 4
/// apart, are Favourite (a star, filled and gold for a favourite), More (the Mac's menu), Show or Hide Panel, and,
/// when the item is open beside the list, Close. The bar has no title, because the title is on the page.
public struct ItemBar<Lead: View, MoreMenu: View>: View {
    private let name: Text
    private let isArchived: Bool
    private let isFavourite: Bool
    private let panelIsShown: Bool
    private let onFavourite: (@MainActor () -> Void)?
    private let onPanel: @MainActor () -> Void
    private let onClose: (@MainActor () -> Void)?
    private let lead: Lead
    private let menu: MoreMenu

    /// Creates an item's bar.
    ///
    /// - Parameters:
    ///   - name: The type's name, or a file's name. An item with no type's name takes ``Words/file``.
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
        name: Text, archived: Bool = false, isFavourite: Bool, panelIsShown: Bool,
        onFavourite: (@MainActor () -> Void)?, onPanel: @escaping @MainActor () -> Void,
        onClose: (@MainActor () -> Void)? = nil,
        @ViewBuilder lead: () -> Lead, @ViewBuilder menu: () -> MoreMenu
    ) {
        self.name = name
        self.isArchived = archived
        self.isFavourite = isFavourite
        self.panelIsShown = panelIsShown
        self.onFavourite = onFavourite
        self.onPanel = onPanel
        self.onClose = onClose
        self.lead = lead()
        self.menu = menu()
    }

    public var body: some View {
        HStack(spacing: Spacing.step4) {
            HStack(spacing: Spacing.step8) {
                lead.frame(width: PartSize.icon, height: PartSize.icon)
                name
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(DesignColor.textSecondary)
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
        .frame(height: PartSize.bar)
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
                name: Text(verbatim: "Sintra by train, the long way round with every stop written down.pdf"),
                isFavourite: false, panelIsShown: false, onClose: nothing
            )
            .frame(width: 420)
        }
        .frame(width: 640)
        .padding(Spacing.step24)
        .background(DesignColor.sheet)
    }

    private func bar(
        name: Text, archived: Bool = false, isFavourite: Bool, panelIsShown: Bool, onClose: (@MainActor () -> Void)?
    ) -> some View {
        ItemBar(
            name: name, archived: archived, isFavourite: isFavourite, panelIsShown: panelIsShown, onFavourite: nothing,
            onPanel: nothing,
            onClose: onClose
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
