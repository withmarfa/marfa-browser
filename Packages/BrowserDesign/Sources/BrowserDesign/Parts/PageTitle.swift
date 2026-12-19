import SwiftUI

/// A page's title: Title 1 with its count on the same baseline, then the page's own controls at the right.
///
/// The title starts 12 in, 48 under the page's top, with 12 below the row. A long title wraps, with its count after
/// it on the first line's baseline. `detail` is one quiet sentence under the title, such as the bin's rule.
///
/// The controls are boxed (28 round icon buttons, capsule commands), so under the edge rule they reach the page's
/// edge, centred on the title's first line, 4 apart. A command in them is always the large size, 28 high. When they
/// would leave the title too little room, as at a large text size, they go under it (``NameAndControls``).
public struct PageTitle<Icon: View, Controls: View>: View {
    private let title: Text
    private let count: Text?
    private let note: Text?
    private let detail: Text?
    private let topSpace: CGFloat
    private let bottomSpace: CGFloat
    private let icon: Icon
    private let controls: Controls

    /// Creates a title.
    ///
    /// - Parameters:
    ///   - title: The page's name.
    ///   - count: How many the page holds, such as "23 items" or "4,812".
    ///   - note: A quiet word after the count, such as "items".
    ///   - detail: One sentence under the title.
    ///   - topSpace: The room above the title row: 48, unless a crumb above it already holds that room.
    ///   - bottomSpace: The room under the row, or under the detail when there is one.
    ///   - icon: What comes before the title, such as a collection's icon at 20 square.
    ///   - controls: The page's own controls, at the right: 28 round icon buttons.
    public init(
        _ title: Text, count: Text? = nil, note: Text? = nil, detail: Text? = nil,
        topSpace: CGFloat = Spacing.step48, bottomSpace: CGFloat = Spacing.step12,
        @ViewBuilder icon: () -> Icon, @ViewBuilder controls: () -> Controls
    ) {
        self.title = title
        self.count = count
        self.note = note
        self.detail = detail
        self.topSpace = topSpace
        self.bottomSpace = bottomSpace
        self.icon = icon()
        self.controls = controls()
    }

    public var body: some View {
        // Top-aligned, with the icon and the controls each centred on the title's first line, so a title that wraps
        // keeps them level with its first line.
        NameAndControls(alignment: .top, spacing: Spacing.step24) {
            HStack(alignment: .top, spacing: Spacing.related) {
                icon
                    .padding(.trailing, -Spacing.tight)
                    .scaledFrame(height: TextStyle.title1.linePoints)
                titleAndDetail
            }
            // Only the title sets its colour: a bordered button builds its fill from the foreground style around it, so
            // a colour set over the controls draws them as if hovered.
            HStack(spacing: Spacing.step4) { controls }
                .fixedSize()
                .environment(\.commandsAreLarge, true)
                .scaledFrame(height: TextStyle.title1.linePoints)
        }
        .padding(.top, topSpace)
        .padding(.leading, Spacing.textEdge)
        .padding(.bottom, bottomSpace)
        .scaledFrame(minHeight: PartSize.titleRow, alignment: .center)
    }

    private var titleAndDetail: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.related) {
                title
                    .textStyle(.title1)
                    .foregroundStyle(DesignColor.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let count {
                    count
                        .textStyle(.title3)
                        .fontWeight(.regular)
                        .monospacedDigit()
                        .foregroundStyle(DesignColor.textSecondary)
                        .fixedSize()
                }
                if let note {
                    note
                        .textStyle(.title3)
                        .fontWeight(.regular)
                        .foregroundStyle(DesignColor.textSecondary)
                        .fixedSize()
                }
            }
            if let detail {
                detail
                    .textStyle(.body)
                    .foregroundStyle(DesignColor.textSecondary)
            }
        }
    }
}

extension PageTitle where Icon == EmptyView {
    /// Creates a title with no icon before it.
    public init(
        _ title: Text, count: Text? = nil, detail: Text? = nil, bottomSpace: CGFloat = Spacing.step12,
        @ViewBuilder controls: () -> Controls
    ) {
        self.init(
            title, count: count, detail: detail, bottomSpace: bottomSpace, icon: { EmptyView() }, controls: controls)
    }
}

extension PageTitle where Icon == EmptyView, Controls == EmptyView {
    /// Creates a title with no icon and no controls.
    public init(_ title: Text, count: Text? = nil, detail: Text? = nil, bottomSpace: CGFloat = Spacing.step12) {
        self.init(
            title, count: count, detail: detail, bottomSpace: bottomSpace, icon: { EmptyView() },
            controls: { EmptyView() })
    }
}

/// Where a page is: its names from the first to the page's own, with a small chevron between them.
///
/// It is the same on every page that has one: 48 under the page's top, 12 in, and 8 above the title it names. The
/// names are in the quiet gray and the page's own name in primary words. With `action`, the first name is a button.
struct PageCrumb: View {
    let names: [Text]
    /// What the first name does, such as going back to the list it names.
    let action: (@MainActor () -> Void)?

    var body: some View {
        HStack(spacing: Spacing.step6) {
            ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                if index > 0 {
                    SymbolIcon(.forward, size: IconSize.crumbChevron)
                        .foregroundStyle(DesignColor.textTertiary)
                }
                if index == 0, let action {
                    Button(action: action) {
                        name.foregroundStyle(DesignColor.textSecondary)
                    }
                    .buttonStyle(.plain)
                } else {
                    name
                        .foregroundStyle(index == names.count - 1 ? DesignColor.text : DesignColor.textSecondary)
                }
            }
        }
        .textStyle(.body)
        .lineLimit(1)
        .truncationMode(.tail)
        .scaledFrame(height: PartSize.crumb)
        .padding(.top, Spacing.step48)
        .padding(.leading, Spacing.textEdge)
        .padding(.bottom, Spacing.headingGap)
        .accessibilityElement(children: action == nil ? .combine : .contain)
    }
}

/// An open collection's heading: where it sits, its icon and name with how many it holds, its own controls, and its
/// description.
///
/// Under the crumb ("Collections, chevron, its name") is the title row: the collection's icon at 20, its name in
/// Title 1 with its count on the same baseline, then Favourite, More and Filter at the right. The description is in the
/// collection's own words, in the reading style, 640 wide at most and 6 under the title row, with 24 clear under it
/// before what the collection holds; with none, its line is not drawn.
public struct CollectionHeading<Icon: View, MoreMenu: View>: View {
    private let parent: Text
    private let title: Text
    private let count: Text?
    private let description: Text?
    private let isFavourite: Bool
    private let filterIsOn: Bool
    private let onOpenParent: (@MainActor () -> Void)?
    private let onFavourite: @MainActor () -> Void
    private let onFilter: @MainActor () -> Void
    private let icon: Icon
    private let menu: MoreMenu

    /// Creates a heading.
    ///
    /// - Parameters:
    ///   - title: The collection's name.
    ///   - count: How many it holds, such as `Words.itemCount(23)`.
    ///   - description: The collection's own words about itself.
    ///   - parent: Where you came from. It is Collections by default.
    ///   - isFavourite: Whether the collection is a favourite.
    ///   - filterIsOn: Whether filters show.
    ///   - onOpenParent: Opens where you came from.
    ///   - onFavourite: Adds the collection to the favourites, or removes it.
    ///   - onFilter: Shows or hides the filters.
    ///   - icon: The collection's icon, 20 square.
    ///   - menu: The items of the More menu.
    public init(
        _ title: Text, count: Text? = nil, description: Text? = nil, parent: Text = Text(Words.collections),
        isFavourite: Bool = false, filterIsOn: Bool = false, onOpenParent: (@MainActor () -> Void)? = nil,
        onFavourite: @escaping @MainActor () -> Void, onFilter: @escaping @MainActor () -> Void,
        @ViewBuilder icon: () -> Icon, @ViewBuilder menu: () -> MoreMenu
    ) {
        self.parent = parent
        self.title = title
        self.count = count
        self.description = description
        self.isFavourite = isFavourite
        self.filterIsOn = filterIsOn
        self.onOpenParent = onOpenParent
        self.onFavourite = onFavourite
        self.onFilter = onFilter
        self.icon = icon()
        self.menu = menu()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageCrumb(names: [parent, title], action: onOpenParent)
            PageTitle(title, count: count, topSpace: 0) {
                icon.scaledFrame(width: PartSize.titleIcon, height: PartSize.titleIcon)
            } controls: {
                IconButton(
                    isFavourite ? .starFilled : .star, isFavourite ? .removeFromFavorites : .addToFavorites,
                    tint: isFavourite ? .star : .quiet, action: onFavourite)
                IconMenu(.more, .more) { menu }
                IconButton(.filter, .filter, isOn: filterIsOn, action: onFilter)
            }
            if let description {
                description
                    .textStyle(.reading)
                    .foregroundStyle(DesignColor.text)
                    .frame(idealWidth: PartSize.description, maxWidth: PartSize.description, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Spacing.textEdge)
                    .padding(.top, Spacing.step6)
                    .padding(.bottom, Spacing.step24)
            }
        }
    }
}

#if DEBUG
struct PageTitleGallery: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step24) {
            PageTitle(Text(Words.bin), detail: Text(Words.binKeeps(days: 60))) {
                CommandButton(command: .emptyBin, action: nothing)
            }
            PageTitle(Text(Words.collections), count: Text(verbatim: "4,812")) {
                IconButton(.filter, .filter, action: nothing)
            }
            PageTitle(
                Text(verbatim: "A title long enough that it has to wrap onto a second line, as a page's title does"),
                count: Text(verbatim: "1,204")
            ) {
                IconButton(.filter, .filter, action: nothing)
            }
            .frame(width: 520)
            CollectionHeading(
                Text(verbatim: "Lisbon, May 2027"), count: Text(Words.itemCount(23)),
                description: Text(
                    verbatim:
                        "Everything for the trip: the flights, the flat in Alfama, the day to Sintra and the places we want to eat."
                ), isFavourite: true, onFavourite: nothing, onFilter: nothing
            ) {
                TypeIcon("lucide:layers", family: .of(type: "core.collection"), size: PartSize.titleIcon)
            } menu: {
                Button(Words.renameCommand.string, action: nothing)
            }
            CollectionHeading(
                Text(verbatim: "Reading list"), count: Text(Words.itemCount(1)), filterIsOn: true,
                onFavourite: nothing, onFilter: nothing
            ) {
                TypeIcon("lucide:layers", family: .of(type: "core.collection"), size: PartSize.titleIcon)
            } menu: {
                Button(Words.renameCommand.string, action: nothing)
            }
        }
        .frame(width: 720, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(Spacing.step24)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") {
    PageTitleGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    PageTitleGallery().preferredColorScheme(.dark)
}
#endif
