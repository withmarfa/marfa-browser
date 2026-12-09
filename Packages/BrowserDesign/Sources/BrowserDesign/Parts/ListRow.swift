import SwiftUI

/// An item in a list: its type's icon, its name, then its columns at fixed widths.
///
/// The row is 36 high, 12 in at each side, with its parts 10 apart and corners of 8. The name takes the room the columns
/// leave, on one line, cut with an ellipsis. The row's state is the one row fill (``RowHighlight``), as a row that opens
/// draws it. The row draws only: the list it is in clicks, selects and opens it. A row inside another (a collection's,
/// or what went to the bin with an item) is drawn `level` steps in.
public struct ListRow<Lead: View, Name: View, Columns: View>: View {
    @State private var isHovered = false
    private let highlight: RowHighlight
    private let level: Int
    private let lead: Lead
    private let name: Name
    private let columns: Columns

    /// Creates a row.
    ///
    /// - Parameters:
    ///   - highlight: Whether the row is selected or the open item.
    ///   - level: How many rows the row is inside.
    ///   - lead: The type's icon, or a task's circle, 16 square.
    ///   - name: The item's name, such as a ``RowName``.
    ///   - columns: The row's columns, each a ``ListCell`` or a ``TierLabel`` in a cell.
    public init(
        highlight: RowHighlight = .none, level: Int = 0, @ViewBuilder lead: () -> Lead, @ViewBuilder name: () -> Name,
        @ViewBuilder columns: () -> Columns = { EmptyView() }
    ) {
        self.highlight = highlight
        self.level = level
        self.lead = lead()
        self.name = name()
        self.columns = columns()
    }

    public var body: some View {
        HStack(spacing: RowSize.list.spacing) {
            lead.scaledFrame(width: PartSize.icon, height: PartSize.icon)
            name
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            columns
        }
        .textStyle(.body)
        .foregroundStyle(DesignColor.text)
        .padding(.leading, RowSize.list.edge + CGFloat(level) * Spacing.nestedStep)
        .padding(.trailing, RowSize.list.edge)
        .scaledFrame(height: RowHeight.list)
        .rowFill(highlight, isHovered: isHovered, radius: RowSize.list.radius)
        .onHover { isHovered = $0 }
    }
}

/// A row's name: the name, then quiet words after it, a favourite's star, or how many it holds.
///
/// "31 highlights" then "from Readwise" in the quiet gray is one name with its `detail`. The detail is cut first, then
/// the name; a count is never cut. A count sits 8 after the name, on its baseline.
public struct RowName: View {
    private let title: Text
    private let detail: Text?
    private let count: Int?
    private let isFavourite: Bool

    /// Creates a name.
    ///
    /// - Parameters:
    ///   - title: The item's name.
    ///   - detail: Quiet words after the name.
    ///   - count: How many the row holds, after its name.
    ///   - isFavourite: Whether a star follows the name.
    public init(_ title: Text, detail: Text? = nil, count: Int? = nil, isFavourite: Bool = false) {
        self.title = title
        self.detail = detail
        self.count = count
        self.isFavourite = isFavourite
    }

    public var body: some View {
        HStack(spacing: Spacing.step6) {
            HStack(alignment: .lastTextBaseline, spacing: Spacing.step8) {
                HStack(spacing: Spacing.step4) {
                    title.lineLimit(1).truncationMode(.tail).layoutPriority(1)
                    if let detail {
                        detail.lineLimit(1).truncationMode(.tail).foregroundStyle(DesignColor.textSecondary)
                    }
                }
                if let count {
                    Text(count, format: .number)
                        .monospacedDigit()
                        .foregroundStyle(DesignColor.textSecondary)
                        .fixedSize()
                }
            }
            if isFavourite {
                SymbolIcon(.starFilled, size: IconSize.selectionClose)
                    .foregroundStyle(DesignColor.star)
                    .accessibilityLabel(Text(Words.favourites))
            }
        }
    }
}

/// One column of a row, at its fixed width, in the quiet gray.
///
/// Its words are on one line, cut with an ellipsis. A column at the row's end, such as a time, is set to the trailing
/// edge, in tabular figures.
public struct ListCell<Content: View>: View {
    private let width: CGFloat
    private let alignment: Alignment
    private let content: Content

    /// Creates a column.
    ///
    /// - Parameters:
    ///   - width: The column's width, from ``ColumnWidth``.
    ///   - alignment: Where its content sits: leading, or trailing for a time or a count.
    ///   - content: What the column shows.
    public init(width: CGFloat, alignment: Alignment = .leading, @ViewBuilder content: () -> Content) {
        self.width = width
        self.alignment = alignment
        self.content = content()
    }

    public var body: some View {
        content
            .lineLimit(1)
            .truncationMode(.tail)
            .monospacedDigit()
            .foregroundStyle(DesignColor.textSecondary)
            .scaledFrame(width: width, alignment: alignment)
            .clipped()
    }
}

extension ListCell where Content == Text {
    /// Creates a column of words.
    public init(_ text: Text, width: CGFloat, alignment: Alignment = .leading) {
        self.init(width: width, alignment: alignment) { text }
    }
}

/// Library or Feed, as a small label: gray for Library, the accent tint for Feed, and an outline with no fill for an
/// archived item, which shows Archived in the tier's place.
public struct TierLabel: View {
    /// Which of the tier's looks the label takes.
    public enum Style: Sendable {
        case library
        case feed
        case outline
    }

    private let name: Text
    private let style: Style

    /// Creates a label.
    ///
    /// - Parameters:
    ///   - name: The tier's name, or Archived.
    ///   - style: The look: Library's gray, Feed's accent, or the outline of an archived item.
    public init(_ name: Text, style: Style) {
        self.name = name
        self.style = style
    }

    public var body: some View {
        name
            .textStyle(.callout)
            .lineLimit(1)
            .foregroundStyle(style == .feed ? AnyShapeStyle(.accentText) : AnyShapeStyle(DesignColor.textSecondary))
            .padding(.horizontal, Spacing.tagInset)
            .scaledFrame(height: PartSize.label)
            .background(fill, in: .rect(cornerRadius: Radius.label))
            .overlay {
                if style == .outline {
                    RoundedRectangle(cornerRadius: Radius.label)
                        .strokeBorder(DesignColor.lineStrong, lineWidth: Spacing.hairline)
                }
            }
    }

    private var fill: AnyShapeStyle {
        switch style {
        case .library: AnyShapeStyle(DesignColor.controlFill)
        case .feed: AnyShapeStyle(.accentTint)
        case .outline: AnyShapeStyle(.clear)
        }
    }
}

/// A group heading over rows, such as Today or In Progress, in the quiet gray.
///
/// It is 36 high with its words 8 above the first row under it; the first group of a list is 28 high. A view grouped
/// by status shows how many the group holds, in 12 point, 8 after its name.
public struct GroupHeading: View {
    private let title: Text
    private let count: Int?
    private let isFirst: Bool

    /// Creates a heading.
    ///
    /// - Parameters:
    ///   - title: The group's name.
    ///   - count: How many the group holds.
    ///   - isFirst: Whether it is the list's first group.
    public init(_ title: Text, count: Int? = nil, isFirst: Bool = false) {
        self.title = title
        self.count = count
        self.isFirst = isFirst
    }

    public var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: Spacing.step8) {
            title.lineLimit(1)
            if let count {
                Text(count, format: .number).monospacedDigit()
            }
        }
        .textStyle(.callout)
        .foregroundStyle(DesignColor.textSecondary)
        .padding(.horizontal, Spacing.textEdge)
        .padding(.bottom, Spacing.step8)
        .frame(maxWidth: .infinity, alignment: .bottomLeading)
        .scaledFrame(minHeight: isFirst ? RowHeight.small : RowHeight.list, alignment: .bottomLeading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The names of a list's columns, over its rows: 28 high, in the quiet gray, lined up with the rows' columns.
public struct ColumnLabels<Columns: View>: View {
    private let name: Text
    private let columns: Columns

    /// Creates the labels.
    ///
    /// - Parameters:
    ///   - name: The name column's label.
    ///   - columns: A ``ListCell`` for each column, at the rows' widths.
    public init(_ name: Text, @ViewBuilder columns: () -> Columns) {
        self.name = name
        self.columns = columns()
    }

    public var body: some View {
        HStack(spacing: RowSize.list.spacing) {
            Color.clear.scaledFrame(width: PartSize.icon, height: PartSize.icon)
            name
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            columns
        }
        .textStyle(.callout)
        .foregroundStyle(DesignColor.textSecondary)
        .padding(.horizontal, RowSize.list.edge)
        .scaledFrame(height: RowHeight.small)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// What a page shows when it holds nothing: what is missing, a line saying what to do, and one button, with a second
/// one before it where there is another way on.
///
/// It sits in the middle of the page, lifted 60 above it. A technical reason, such as why a Marfa could not be
/// reached, goes on a quieter line under the detail, and can be selected and copied.
public struct EmptyState: View {
    private let title: Text
    private let detail: Text?
    private let reason: Text?
    private let actionTitle: Text?
    private let actionSymbol: Symbol?
    private let isDefaultAction: Bool
    private let onAction: (@MainActor () -> Void)?
    private var other: (title: Text, action: @MainActor () -> Void)?

    /// Creates the message.
    ///
    /// - Parameters:
    ///   - title: What is missing, such as "No items yet".
    ///   - detail: What to do, such as "Drop files here to add them."
    ///   - reason: The technical reason, when there is one.
    ///   - actionTitle: The button's words, such as New Item.
    ///   - actionSymbol: The icon before the button's words, or `nil` for none.
    ///   - isDefaultAction: Whether the button is the window's default, the main command that Return chooses.
    ///   - onAction: What the button does.
    public init(
        _ title: Text, detail: Text? = nil, reason: Text? = nil, actionTitle: Text? = nil,
        actionSymbol: Symbol? = .plus, isDefaultAction: Bool = false, onAction: (@MainActor () -> Void)? = nil
    ) {
        self.title = title
        self.detail = detail
        self.reason = reason
        self.actionTitle = actionTitle
        self.actionSymbol = actionSymbol
        self.isDefaultAction = isDefaultAction
        self.onAction = onAction
    }

    public var body: some View {
        VStack(spacing: Spacing.step8) {
            Spacer(minLength: 0)
            title.textStyle(.title3).foregroundStyle(DesignColor.text)
            if let detail {
                detail
                    .textStyle(.body)
                    .foregroundStyle(DesignColor.textSecondary)
                    .scaledFrame(maxWidth: PartSize.emptyDetail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let reason {
                reason
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.textTertiary)
                    .scaledFrame(maxWidth: PartSize.emptyDetail)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            if let actionTitle, let onAction {
                HStack(spacing: Spacing.step8) {
                    if let other {
                        CommandButton(.standard, action: other.action) { other.title }
                    }
                    CommandButton(isDefaultAction ? .main : .standard, action: onAction) {
                        HStack(spacing: Spacing.step6) {
                            if let actionSymbol { SymbolIcon(actionSymbol, size: IconSize.smallButton) }
                            actionTitle
                        }
                    }
                    .keyboardShortcut(isDefaultAction ? .defaultAction : nil)
                }
                .padding(.top, Spacing.tight)
            }
            Color.clear.frame(height: PartSize.emptyLift)
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.center)
        // Its wrapped text would otherwise make the least height one measured at a width of nothing, which the system's
        // inspector asks for, and the window would lay out taller than it is.
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }

    /// The message with a second button before its own, such as "Use a Different Marfa…" beside Try Again.
    public func otherAction(_ title: Text, action: @escaping @MainActor () -> Void) -> EmptyState {
        var message = self
        message.other = (title, action)
        return message
    }
}

#if DEBUG
struct ListRowGallery: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ColumnLabels(Text(Words.columnName)) {
                ListCell(Text(verbatim: "Type"), width: ColumnWidth.type)
                ListCell(Text(verbatim: "Source"), width: ColumnWidth.source)
                ListCell(Text(Words.columnTier), width: ColumnWidth.tier)
                ListCell(Text(verbatim: "Created"), width: ColumnWidth.time, alignment: .trailing)
            }
            GroupHeading(Text(verbatim: "Today"), isFirst: true)
            row("Lisbon in May: what we decided", "Note", "Marfa Browser", false, "09:14", highlight: .none)
            row("Tram 28: the full route", "Bookmark", "Raindrop.io", true, "18:52", highlight: .selected)
            archivedRow
            GroupHeading(Text(verbatim: "In Progress"), count: 3)
            ListRow(highlight: .current) {
                SymbolIcon(.taskInProgress)
            } name: {
                RowName(Text(verbatim: "31 highlights"), detail: Text(verbatim: "from Readwise"), isFavourite: true)
            } columns: {
                ListCell(Text(verbatim: "07:30"), width: ColumnWidth.time, alignment: .trailing)
            }
            ListRow(level: 1) {
                TypeIcon("lucide:layers", family: .of(type: "core.collection"))
            } name: {
                RowName(
                    Text(verbatim: "A name long enough that the row has to cut it with an ellipsis at its end"),
                    count: 31)
            } columns: {
                ListCell(Text(verbatim: "Yesterday"), width: ColumnWidth.time, alignment: .trailing)
            }
            EmptyState(
                Text(Words.emptyListTitle), detail: Text(Words.emptyListDetail), actionTitle: Text(Words.newItem),
                onAction: nothing
            )
            .frame(height: 220)
            EmptyState(
                Text(verbatim: "Can’t reach marfa.example.com"),
                detail: Text(verbatim: "Check that this Mac is online, then try again."),
                reason: Text(verbatim: "The request timed out."), actionTitle: Text(Words.tryAgain), actionSymbol: nil,
                isDefaultAction: true, onAction: nothing
            )
            .frame(height: 260)
        }
        .frame(width: 900)
        .padding(Spacing.step24)
        .background(DesignColor.sheet)
    }

    private var archivedRow: some View {
        ListRow {
            TypeIcon(nil, family: .of(type: "core.note"))
        } name: {
            RowName(Text(verbatim: "Old flat listings, Rua da Rosa"))
        } columns: {
            ListCell(Text(verbatim: "Bookmark"), width: ColumnWidth.type)
            ListCell(Text(verbatim: "Raindrop.io"), width: ColumnWidth.source)
            ListCell(width: ColumnWidth.tier) { TierLabel(Text(Words.archived), style: .outline) }
            ListCell(Text(verbatim: "08:40"), width: ColumnWidth.time, alignment: .trailing)
        }
    }

    private func row(
        _ title: String, _ type: String, _ source: String, _ feed: Bool, _ time: String, highlight: RowHighlight
    ) -> some View {
        ListRow(highlight: highlight) {
            TypeIcon(nil, family: .of(type: "core.note"))
        } name: {
            RowName(Text(verbatim: title))
        } columns: {
            ListCell(Text(verbatim: type), width: ColumnWidth.type)
            ListCell(Text(verbatim: source), width: ColumnWidth.source)
            ListCell(width: ColumnWidth.tier) {
                TierLabel(feed ? Text(Words.feed) : Text(Words.library), style: feed ? .feed : .library)
            }
            ListCell(Text(verbatim: time), width: ColumnWidth.time, alignment: .trailing)
        }
    }
}

#Preview("Light") {
    ListRowGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    ListRowGallery().preferredColorScheme(.dark)
}
#endif
