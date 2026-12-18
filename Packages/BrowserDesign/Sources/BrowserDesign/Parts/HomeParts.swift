import SwiftUI

/// A section's heading on a page such as Home: its name in Title 3, how many it holds after it, and Show All at the
/// end, all three on the name's baseline.
///
/// It is at least 24 high, with its words 12 in from both edges, so Show All ends on the line the cards and the rows'
/// times under it end on. Show All is quiet words at the body size, the count's size. A view or a collection on Home
/// carries its own icon before its name, centred on the name, so it never reads as one of Home's own sections. A long
/// name is cut with an ellipsis; the count never is.
public struct SectionHeading<Icon: View>: View {
    private let title: Text
    private let count: Text?
    private let actionTitle: Text?
    private let onAction: (@MainActor () -> Void)?
    private let icon: Icon

    /// Creates a heading.
    ///
    /// - Parameters:
    ///   - title: The section's name.
    ///   - count: How many it holds, such as "3,950" or "47 today".
    ///   - actionTitle: The button's words, Show All by default; `nil` with no `onAction` draws no button.
    ///   - onAction: What the button does.
    ///   - icon: The icon of a view or a collection, 14 square.
    public init(
        _ title: Text, count: Text? = nil, actionTitle: Text? = nil, onAction: (@MainActor () -> Void)? = nil,
        @ViewBuilder icon: () -> Icon
    ) {
        self.title = title
        self.count = count
        self.actionTitle = actionTitle
        self.onAction = onAction
        self.icon = icon()
    }

    public var body: some View {
        HStack(spacing: Spacing.step8) {
            icon
            HStack(alignment: .firstTextBaseline, spacing: Spacing.step8) {
                title
                    .textStyle(.title3)
                    .foregroundStyle(DesignColor.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .accessibilityAddTraits(.isHeader)
                if let count {
                    count
                        .textStyle(.body)
                        .monospacedDigit()
                        .foregroundStyle(DesignColor.textSecondary)
                        .fixedSize()
                }
                Spacer(minLength: Spacing.step8)
                if let onAction {
                    CommandButton(.plain, minimumWidth: 0, action: onAction) {
                        actionTitle ?? Text(Words.showAll)
                    }
                    .fixedSize()
                }
            }
        }
        .padding(.horizontal, Spacing.textEdge)
        .scaledFrame(minHeight: PartSize.sectionHeading)
    }
}

extension SectionHeading where Icon == EmptyView {
    /// Creates a heading of one of Home's own sections, with no icon.
    public init(
        _ title: Text, count: Text? = nil, actionTitle: Text? = nil, onAction: (@MainActor () -> Void)? = nil
    ) {
        self.init(title, count: count, actionTitle: actionTitle, onAction: onAction) { EmptyView() }
    }
}

/// A favourite on Home: the item's icon and its name on the gray control fill, 36 high.
///
/// A click opens the item.
public struct FavouriteTile<Icon: View>: View {
    private let name: Text
    private let open: @MainActor () -> Void
    private let icon: Icon

    /// Creates a tile.
    ///
    /// - Parameters:
    ///   - name: The item's name, cut with an ellipsis when the line is too short for it.
    ///   - open: Opens the item.
    ///   - icon: The item's type icon, 16 square.
    public init(_ name: Text, open: @escaping @MainActor () -> Void, @ViewBuilder icon: () -> Icon) {
        self.name = name
        self.open = open
        self.icon = icon()
    }

    public var body: some View {
        Button(action: open) {
            HStack(spacing: Spacing.step8) {
                icon.scaledFrame(width: PartSize.icon, height: PartSize.icon)
                name.lineLimit(1).truncationMode(.tail)
            }
            .textStyle(.body)
            .foregroundStyle(DesignColor.text)
            .padding(.leading, Spacing.related)
            .padding(.trailing, Spacing.textEdge)
            .scaledFrame(height: PartSize.tile)
            .background(DesignColor.controlFill, in: .rect(cornerRadius: Radius.row))
            .contentShape(.rect(cornerRadius: Radius.row))
        }
        .buttonStyle(.plain)
    }
}

/// Favourites side by side, 8 apart, wrapping onto more lines, 12 in.
public struct FavouriteTiles<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        FlowLayout(spacing: Spacing.step8) { content }
            .padding(.horizontal, Spacing.textEdge)
    }
}

/// An item as a card in a gallery: a preview 4 by 3, its name on two lines at most, and quiet facts under it.
///
/// A card's words are each a size under a row's, so five cards sit across a page without crowding: the name in
/// Callout, the facts in Subheadline at the regular weight, and the excerpt in Caption.
/// The preview shows the item's picture when it has one, its first words when it is text, or the fill of its type. A
/// badge at its top left carries the type's icon. A selected card has a ring round its preview and a tick at its top
/// right, in the accent while the list has the keyboard in the key window (`selectionIsActive`) and gray otherwise.
public struct ItemCard<Preview: View, Icon: View, Meta: View>: View {
    private let title: Text
    private let excerpt: Text?
    private let fill: Color?
    @Environment(\.selectionIsActive) private var selectionIsActive
    private let isSelected: Bool
    private let preview: Preview
    private let icon: Icon
    private let meta: Meta

    /// Creates a card.
    ///
    /// - Parameters:
    ///   - title: The item's name.
    ///   - excerpt: The item's first words, for a text item with no picture.
    ///   - fill: The fill of the preview when there is no excerpt, such as the type family's ``TypeFamily/fill``.
    ///   - isSelected: Whether the card is selected.
    ///   - preview: The item's picture, filling the preview; leave it empty for none.
    ///   - icon: The type's icon, 14 square.
    ///   - meta: Quiet facts, such as where it came from and when, 8 apart.
    public init(
        _ title: Text, excerpt: Text? = nil, fill: Color? = nil, isSelected: Bool = false,
        @ViewBuilder preview: () -> Preview,
        @ViewBuilder icon: () -> Icon, @ViewBuilder meta: () -> Meta
    ) {
        self.title = title
        self.excerpt = excerpt
        self.fill = fill
        self.isSelected = isSelected
        self.preview = preview()
        self.icon = icon()
        self.meta = meta()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step8) {
            face
            title
                .textStyle(.callout)
                .foregroundStyle(DesignColor.text)
                .lineLimit(2)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Spacing.step8) { meta }
                .textStyle(.subheadline).fontWeight(.regular)
                .foregroundStyle(DesignColor.textSecondary)
                .lineLimit(1)
                .padding(.top, -Spacing.step6)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var selectionStyle: AnyShapeStyle {
        selectionIsActive ? AnyShapeStyle(.tint) : AnyShapeStyle(DesignColor.textSecondary)
    }

    private var face: some View {
        Color.clear
            .aspectRatio(PartSize.cardRatio, contentMode: .fit)
            .background(excerpt == nil ? fill ?? DesignColor.controlFill : DesignColor.raised)
            .overlay { preview }
            .overlay(alignment: .topLeading) {
                if let excerpt {
                    excerpt
                        .textStyle(.caption)
                        .foregroundStyle(DesignColor.textSecondary)
                        .lineLimit(nil)
                        .padding(.top, PartSize.cardBadge + Spacing.step8 + Spacing.step4)
                        .padding(.horizontal, Spacing.step12)
                }
            }
            .clipShape(.rect(cornerRadius: Radius.row))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.row)
                    .strokeBorder(DesignColor.line, lineWidth: Spacing.hairline)
            }
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: Radius.row)
                        .inset(by: -Spacing.tight)
                        .strokeBorder(selectionStyle, lineWidth: Spacing.tight)
                }
            }
            .overlay(alignment: .topLeading) {
                icon
                    .frame(width: PartSize.cardBadge, height: PartSize.cardBadge)
                    .background(DesignColor.raised, in: .rect(cornerRadius: Radius.input))
                    .overlay {
                        RoundedRectangle(cornerRadius: Radius.input)
                            .strokeBorder(DesignColor.line, lineWidth: Spacing.hairline)
                    }
                    .padding(Spacing.step8)
            }
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    SymbolIcon(.check, size: IconSize.mark)
                        .foregroundStyle(selectionIsActive ? DesignColor.onAccent : DesignColor.sheet)
                        .frame(width: PartSize.cardTick, height: PartSize.cardTick)
                        .background(selectionStyle, in: .circle)
                        .padding(Spacing.step8)
                }
            }
    }
}

/// The line at the foot of Home: facts about the Marfa at the left, 16 apart, and the last backup at the right.
public struct StatusLine<Facts: View>: View {
    private let trailing: Text?
    private let facts: Facts

    /// Creates the line.
    ///
    /// - Parameters:
    ///   - trailing: What sits at the right, such as when the Marfa was last backed up.
    ///   - facts: The facts, such as the address and how many items it holds.
    public init(trailing: Text? = nil, @ViewBuilder facts: () -> Facts) {
        self.trailing = trailing
        self.facts = facts()
    }

    public var body: some View {
        HStack(spacing: Spacing.step16) {
            facts
            Spacer(minLength: 0)
            if let trailing { trailing }
        }
        .textStyle(.callout)
        .monospacedDigit()
        .lineLimit(1)
        .foregroundStyle(DesignColor.textSecondary)
        .padding(.horizontal, Spacing.textEdge)
        .padding(.bottom, Spacing.step16)
    }
}

/// One way things arrive in an empty Marfa: an icon, what to do and a line under it.
///
/// A click starts it.
public struct ArrivalWay: Identifiable {
    public var id: Words { title }
    public var symbol: Symbol
    public var title: Words
    public var detail: Text?
    public var action: @MainActor () -> Void

    public init(_ title: Words, symbol: Symbol, detail: Text? = nil, action: @escaping @MainActor () -> Void) {
        self.title = title
        self.symbol = symbol
        self.detail = detail
        self.action = action
    }
}

/// What an empty Marfa shows in place of its sections: what is the matter, what to do, and one calm list of the ways
/// things arrive, in the middle of the page.
public struct EmptyMarfa: View {
    private let title: Text
    private let detail: Text?
    private let ways: [ArrivalWay]

    /// Creates the page.
    ///
    /// - Parameters:
    ///   - title: Such as "Your Marfa is empty".
    ///   - detail: What to do.
    ///   - ways: The ways things arrive, each a row that starts it.
    public init(_ title: Text, detail: Text? = nil, ways: [ArrivalWay]) {
        self.title = title
        self.detail = detail
        self.ways = ways
    }

    public var body: some View {
        // Placed and lifted as an empty list's message is, with the list of ways 24 under its words.
        VStack(spacing: Spacing.step8) {
            Spacer(minLength: 0)
            VStack(spacing: Spacing.step24) {
                VStack(spacing: Spacing.step8) {
                    title.textStyle(.title3).foregroundStyle(DesignColor.text)
                    if let detail {
                        detail.textStyle(.body).foregroundStyle(DesignColor.textSecondary)
                    }
                }
                SurfaceGroup {
                    ForEach(ways.indices, id: \.self) { index in
                        let way = ways[index]
                        ChoiceRow(Text(way.title), detail: way.detail, symbol: way.symbol, action: way.action)
                    }
                }
                .scaledFrame(width: PartSize.ways)
            }
            Color.clear.frame(height: PartSize.emptyLift)
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A choice that leads on, as a row of a ``SurfaceGroup``: its icon when it has one, its name, a line under it and a
/// chevron.
///
/// The row is a button with the hover fill under the pointer. It is focusable, so Tab and a list's `focused(_:equals:)`
/// reach it with Full Keyboard Access off as well as on, and the system's focus ring, inset to stay inside the group's
/// edge, shows which row has the keyboard. A focused plain-style button does not take Return or Space from the system,
/// so the row chooses on both. Arrows between the rows of a list are the list's.
public struct ChoiceRow: View {
    private let title: Text
    private let detail: Text?
    private let symbol: Symbol?
    private let minHeight: CGFloat
    private let action: @MainActor () -> Void
    @State private var isHovered = false

    /// Creates the row.
    ///
    /// - Parameters:
    ///   - title: What the choice is.
    ///   - detail: One line under it.
    ///   - symbol: Its icon. Leave it out unless every row of the list has one.
    ///   - minHeight: The row's least height at the base text size.
    ///   - action: What choosing it does.
    public init(
        _ title: Text, detail: Text? = nil, symbol: Symbol? = nil, minHeight: CGFloat = PartSize.wayRow,
        action: @escaping @MainActor () -> Void
    ) {
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.minHeight = minHeight
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.step12) {
                if let symbol {
                    SymbolIcon(symbol, size: PartSize.icon, box: PartSize.label)
                        .foregroundStyle(DesignColor.textSecondary)
                }
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    title.textStyle(.body).foregroundStyle(DesignColor.text)
                    if let detail {
                        detail.textStyle(.callout).foregroundStyle(DesignColor.textSecondary)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                SymbolIcon(.forward, size: IconSize.rowChevron)
                    .foregroundStyle(DesignColor.textTertiary)
            }
            .padding(.vertical, Spacing.step8)
            .padding(.leading, symbol == nil ? Spacing.textEdge : Spacing.statusInset)
            .padding(.trailing, Spacing.textEdge)
            .scaledFrame(minHeight: minHeight)
            .background(isHovered ? DesignColor.hover : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contentShape(.focusEffect, RoundedRectangle(cornerRadius: Radius.row).inset(by: Spacing.step4))
        .focusable()
        .onKeyPress(keys: [.return, .space]) { _ in
            action()
            return .handled
        }
        .onHover { isHovered = $0 }
    }
}

#if DEBUG
struct HomePartsGallery: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.section) {
            VStack(alignment: .leading, spacing: Spacing.headingGap) {
                SectionHeading(Text(Words.favorites))
                FavouriteTiles {
                    FavouriteTile(Text(verbatim: "Packing list for Lisbon"), open: nothing) {
                        TypeIcon(nil, family: .of(type: "core.note"))
                    }
                    FavouriteTile(Text(verbatim: "Household budget 2026"), open: nothing) {
                        TypeIcon(nil, family: .of(type: "core.table"))
                    }
                }
            }
            VStack(alignment: .leading, spacing: Spacing.headingGap) {
                SectionHeading(Text(Words.library), count: Text(verbatim: "3,950"), onAction: nothing)
                HStack(alignment: .top, spacing: Spacing.gutter) {
                    ItemCard(Text(verbatim: "azulejos.jpg"), preview: { EmptyView() }) {
                        TypeIcon(nil, family: .of(type: "core.image"), size: PartSize.smallIcon)
                    } meta: {
                        Text(verbatim: "Lisbon folder")
                        Text(verbatim: "18:38")
                    }
                    ItemCard(
                        Text(verbatim: "Lisbon in May: what we decided"),
                        excerpt: Text(verbatim: "Four nights in Lisbon, 14 to 18 May. Inês and Tom join us."),
                        isSelected: true, preview: { EmptyView() }
                    ) {
                        TypeIcon(nil, family: .of(type: "core.note"), size: PartSize.smallIcon)
                    } meta: {
                        Text(verbatim: "Marfa Browser")
                        Text(verbatim: "09:14")
                    }
                }
                .padding(.horizontal, Spacing.textEdge)
            }
            SectionHeading(Text(verbatim: "Lisbon, May 2027"), count: Text(verbatim: "23"), onAction: nothing) {
                TypeIcon("lucide:layers", family: .of(type: "core.collection"), size: PartSize.smallIcon)
            }
            StatusLine(trailing: Text(verbatim: "Backed up today at 03:00")) {
                Text(verbatim: "mira.marfa.so")
                Text(verbatim: "4,812 items")
            }
            EmptyMarfa(
                Text(Words.emptyMarfaTitle), detail: Text(Words.emptyMarfaDetail),
                ways: [
                    ArrivalWay(.addFiles, symbol: .upload, action: nothing),
                    ArrivalWay(.emptyMarfaPlugin, symbol: .plugin, action: nothing),
                    ArrivalWay(.emptyMarfaAgent, symbol: .bolt, action: nothing),
                ]
            )
            .frame(height: 360)
        }
        .frame(width: 720)
        .padding(Spacing.step24)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") {
    HomePartsGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    HomePartsGallery().preferredColorScheme(.dark)
}
#endif
