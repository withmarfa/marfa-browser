import SwiftUI

/// The size of a row, which sets its height, its inner edge and its icon.
public enum RowSize: Sendable, CaseIterable {
    /// A list row, 36 high.
    case list
    /// A compact row, 32 high, for the folded list and panels.
    case compact
    /// A row in the sidebar or the list of sections, 30 high.
    case sidebar

    /// The row's height.
    public var height: CGFloat {
        switch self {
        case .list: RowHeight.list
        case .compact: RowHeight.compact
        case .sidebar: RowHeight.sidebar
        }
    }

    /// How far the row's content sits in from each end.
    public var edge: CGFloat { self == .list ? Spacing.step12 : Spacing.step8 }

    /// The space between the row's leading mark, its name and what follows.
    public var spacing: CGFloat { self == .list ? Spacing.related : Spacing.step8 }

    /// The side of the row's leading mark.
    public var iconSize: CGFloat { self == .sidebar ? PartSize.smallIcon : PartSize.icon }

    /// The row's corner radius.
    public var radius: CGFloat { self == .list ? Radius.row : Radius.field }
}

/// How a row is filled, because a row's state is a fill and never a line.
///
/// Every row draws its state with `rowFill(_:isHovered:radius:)`, so a list row and a row that opens fill alike.
public enum RowHighlight: Sendable {
    case none
    /// The open row, or the current place.
    case current
    /// One of the selected rows.
    case selected

    /// The fill a row in this state takes, with the pointer over it or not.
    ///
    /// A selected row is the accent tint, or the current fill while its list does not have the keyboard in the key
    /// window (``SelectionFillStyle``). The pointer changes only a row with no other state.
    func fill(isHovered: Bool) -> RowFill {
        switch self {
        case .selected: .selection
        case .current: .current
        case .none: isHovered ? .hover : .clear
        }
    }
}

/// The fills a row's state is drawn in.
enum RowFill: Sendable, Equatable {
    case clear, hover, selection, current

    var style: AnyShapeStyle {
        switch self {
        case .clear: AnyShapeStyle(.clear)
        case .hover: AnyShapeStyle(DesignColor.hover)
        case .selection: AnyShapeStyle(.selectionFill)
        case .current: AnyShapeStyle(DesignColor.current)
        }
    }
}

extension View {
    /// Fills this row for its state, in a rounded rectangle of `radius`, and lets the whole shape take clicks.
    ///
    /// - Parameters:
    ///   - highlight: Whether the row is selected, current or neither.
    ///   - isHovered: Whether the pointer is over the row.
    ///   - radius: The row's corner radius, such as ``RowSize/radius``.
    public func rowFill(_ highlight: RowHighlight, isHovered: Bool, radius: CGFloat) -> some View {
        background(highlight.fill(isHovered: isHovered).style, in: .rect(cornerRadius: radius))
            .contentShape(.rect(cornerRadius: radius))
    }
}

/// A row that can hold others: a type with types under it, or a collection with collections in it.
///
/// A row has one leading mark. At rest it is the row's own icon. While the pointer is over a row that holds others,
/// the icon becomes a gray chevron in the same spot: clicking the chevron shows or hides what is inside, and
/// clicking the name opens the row's place. A row that holds nothing changes only its fill under the pointer.
/// Draw what is inside as rows one `level` deeper.
///
/// Show what is inside by default: start `isExpanded` at `true`, so a type with types under it opens with them
/// showing, and the person hides them with the chevron.
///
/// A row on its own takes the keyboard: Tab (with the Mac's full keyboard access) focuses it, Return or Space opens
/// its place, and, for a row that holds others, the right arrow shows what is inside and the left arrow hides it. A
/// row in a `List` (`inList`) adds no focus and no keys, so the list's own navigation, ring and Space stay the
/// system's.
public struct OpeningRow<Lead: View, Label: View, Trailing: View>: View {
    @State private var isHovered = false
    private let size: RowSize
    private let level: Int
    private let highlight: RowHighlight
    private let isExpanded: Binding<Bool>?
    private let showsChevron: Bool?
    private let inList: Bool
    private let open: @MainActor () -> Void
    private let lead: Lead
    private let label: Label
    private let trailing: Trailing

    /// Creates a row.
    ///
    /// - Parameters:
    ///   - size: The row's size.
    ///   - level: How many rows the row is inside.
    ///   - highlight: Whether the row is current or selected.
    ///   - isExpanded: Whether what is inside the row shows, or `nil` for a row that holds nothing.
    ///   - inList: Whether the row is in a `List`, which then handles focus and the keyboard.
    ///   - open: Opens the row's place.
    ///   - lead: The row's own icon, at the row's `iconSize`.
    ///   - label: The row's name.
    ///   - trailing: What ends the row, such as a ``RowCount``.
    public init(
        size: RowSize = .list, level: Int = 0, highlight: RowHighlight = .none, isExpanded: Binding<Bool>? = nil,
        inList: Bool = false, open: @escaping @MainActor () -> Void, @ViewBuilder lead: () -> Lead,
        @ViewBuilder label: () -> Label, @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.init(
            size: size, level: level, highlight: highlight, isExpanded: isExpanded, showsChevron: nil, inList: inList,
            open: open,
            lead: lead, label: label, trailing: trailing)
    }

    init(
        size: RowSize, level: Int, highlight: RowHighlight, isExpanded: Binding<Bool>?, showsChevron: Bool?,
        inList: Bool, open: @escaping @MainActor () -> Void, @ViewBuilder lead: () -> Lead,
        @ViewBuilder label: () -> Label,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.size = size
        self.level = level
        self.highlight = highlight
        self.isExpanded = isExpanded
        self.showsChevron = showsChevron
        self.inList = inList
        self.open = open
        self.lead = lead()
        self.label = label()
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(spacing: size.spacing) {
            leadingMark
            label
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .textStyle(.body)
        .foregroundStyle(DesignColor.text)
        .padding(.leading, size.edge + CGFloat(level) * Spacing.nestedStep)
        .padding(.trailing, size.edge)
        .scaledFrame(height: size.height)
        .rowFill(highlight, isHovered: showsChevron ?? isHovered, radius: size.radius)
        .onTapGesture(perform: open)
        .onHover { isHovered = $0 }
        .modifier(RowKeyboard(isOff: inList, isExpanded: isExpanded, open: open))
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .accessibilityRepresentation {
            if let isExpanded {
                DisclosureGroup(isExpanded: isExpanded) {
                    EmptyView()
                } label: {
                    Button(action: open) { label }
                }
            } else {
                Button(action: open) { label }
            }
        }
    }

    /// What a key does to a row.
    enum KeyAction: Sendable {
        case open, expand, collapse
    }

    /// What a key does to a row, or `nil` when the row leaves the key alone.
    ///
    /// - Parameters:
    ///   - key: The key pressed.
    ///   - isExpanded: Whether what is inside the row shows, or `nil` for a row that holds nothing.
    static func keyAction(_ key: KeyEquivalent, isExpanded: Bool?) -> KeyAction? {
        switch key {
        case .return, .space: .open
        case .rightArrow: isExpanded == false ? .expand : nil
        case .leftArrow: isExpanded == true ? .collapse : nil
        default: nil
        }
    }

    @ViewBuilder private var leadingMark: some View {
        if let isExpanded, showsChevron ?? isHovered {
            SymbolIcon(
                isExpanded.wrappedValue ? .chevronDown : .forward, size: PartSize.chevron, box: size.iconSize
            )
            .foregroundStyle(DesignColor.textSecondary)
            .contentShape(Rectangle())
            .onTapGesture { isExpanded.wrappedValue.toggle() }
        } else {
            lead.scaledFrame(width: size.iconSize, height: size.iconSize)
        }
    }
}

/// Makes a row take the keyboard, unless a list is there to do it.
private struct RowKeyboard: ViewModifier {
    let isOff: Bool
    let isExpanded: Binding<Bool>?
    let open: @MainActor () -> Void

    func body(content: Content) -> some View {
        content
            .focusable(!isOff)
            .focusEffectDisabled(isOff)
            .onKeyPress(keys: [.return, .space, .rightArrow, .leftArrow]) { press in
                guard !isOff else { return .ignored }
                switch OpeningRow<EmptyView, EmptyView, EmptyView>.keyAction(
                    press.key, isExpanded: isExpanded?.wrappedValue)
                {
                case .open: open()
                case .expand: isExpanded?.wrappedValue = true
                case .collapse: isExpanded?.wrappedValue = false
                case nil: return .ignored
                }
                return .handled
            }
    }
}

/// How many a row holds, at the row's end: quiet, in tabular figures.
public struct RowCount: View {
    private let count: Int

    public init(_ count: Int) {
        self.count = count
    }

    public var body: some View {
        Text(count, format: .number)
            .textStyle(.callout)
            .monospacedDigit()
            .foregroundStyle(DesignColor.textSecondary)
    }
}

#if DEBUG
/// What a control in a part's preview does.
@MainActor func nothing() {}

struct OpeningRowGallery: View {
    var body: some View {
        HStack(alignment: .top, spacing: Spacing.step24) {
            column(size: .sidebar, filesOpen: false, pointerOnFiles: false)
            column(size: .sidebar, filesOpen: false, pointerOnFiles: true)
            column(size: .sidebar, filesOpen: true, pointerOnFiles: false)
            column(size: .sidebar, filesOpen: true, pointerOnFiles: true)
            column(size: .list, filesOpen: true, pointerOnFiles: true)
            listColumn
        }
        .padding(Spacing.step24)
        .background(DesignColor.sheet)
    }

    /// Rows inside a `List`, which keeps the focus ring and the keys for itself.
    private var listColumn: some View {
        List {
            row(
                "Highlights", icon: "lucide:highlighter", type: "core.highlight", count: 731, size: .sidebar,
                inList: true)
            row(
                "Bookmarks", icon: "lucide:bookmark", type: "core.bookmark", count: 540, size: .sidebar,
                highlight: .current, inList: true)
            row("Files", icon: "lucide:file", type: "core.file", count: 468, size: .sidebar, inList: true)
        }
        .listStyle(.sidebar)
        .frame(width: 216, height: 120)
    }

    private func column(size: RowSize, filesOpen: Bool, pointerOnFiles: Bool) -> some View {
        VStack(spacing: Spacing.hairline) {
            row("Highlights", icon: "lucide:highlighter", type: "core.highlight", count: 731, size: size)
            row(
                "Bookmarks", icon: "lucide:bookmark", type: "core.bookmark", count: 540, size: size,
                highlight: size == .list ? .selected : .current)
            row(
                "Files", icon: "lucide:file", type: "core.file", count: 468, size: size,
                isExpanded: .constant(filesOpen), showsChevron: pointerOnFiles)
            if filesOpen {
                row("Images", icon: "lucide:file-image", type: "core.file.image", count: 214, size: size, level: 1)
                row("Audio", icon: "lucide:file-music", type: "core.file.audio", count: 38, size: size, level: 1)
                row("Web Pages", icon: "lucide:globe", type: "core.file.webpage", count: 61, size: size, level: 1)
            }
            row(
                "Notes with a name too long to fit in the row", icon: "lucide:sticky-note", type: "core.note",
                count: 4812, size: size)
        }
        .frame(width: size == .list ? 320 : 216)
    }

    private func row(
        _ name: String, icon: String, type: String, count: Int, size: RowSize, level: Int = 0,
        highlight: RowHighlight = .none, isExpanded: Binding<Bool>? = nil, showsChevron: Bool = false,
        inList: Bool = false
    ) -> some View {
        OpeningRow(
            size: size, level: level, highlight: highlight, isExpanded: isExpanded, showsChevron: showsChevron,
            inList: inList, open: nothing
        ) {
            TypeIcon(icon, family: .of(type: type), size: size.iconSize)
        } label: {
            Text(verbatim: name)
        } trailing: {
            RowCount(count)
        }
    }
}

#Preview("Light") {
    OpeningRowGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    OpeningRowGallery().preferredColorScheme(.dark)
}
#endif
