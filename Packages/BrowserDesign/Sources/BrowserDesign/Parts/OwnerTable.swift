import SwiftUI

/// How a column's words are set: plain words, or figures and times, which take monospaced digits.
public enum OwnerColumnKind: Sendable {
    case text
    case numeric
}

/// One column after the name in an ``OwnerTable``.
///
/// Its width is fixed. In a narrow table it is dropped before the name column gets narrower than its minimum: the
/// column with the lowest `priority` goes first, and of equals the one further right.
public struct OwnerColumn {
    let title: Text
    let width: CGFloat
    let priority: Int
    let kind: OwnerColumnKind
    let alignsTrailing: Bool

    /// - Parameters:
    ///   - title: The column's label, in the subheadline style.
    ///   - width: The column's width, a ``ColumnWidth``.
    ///   - priority: How long the column is kept as the table narrows: a higher number is kept longer.
    ///   - kind: Whether its cells are words, figures or times.
    ///   - alignsTrailing: Whether its cells are set to the column's trailing edge.
    public init(
        _ title: Text, width: CGFloat, priority: Int, kind: OwnerColumnKind = .text, alignsTrailing: Bool = false
    ) {
        self.title = title
        self.width = width
        self.priority = priority
        self.kind = kind
        self.alignsTrailing = alignsTrailing
    }
}

/// What one cell of an ``OwnerTable`` shows: its words in the quiet gray, a second line under them, and a dot before
/// them when it needs the person or something is under way.
public struct OwnerCell: View {
    let text: Text
    let detail: Text?
    let tone: RowStatusTone

    /// - Parameters:
    ///   - text: The cell's words.
    ///   - detail: A quiet line under them, which wraps.
    ///   - tone: How the cell stands: plain words for a good state, an orange dot and orange words for what needs the
    ///     person, a spinner for what is under way.
    public init(_ text: Text, detail: Text? = nil, tone: RowStatusTone = .quiet) {
        self.text = text
        self.detail = detail
        self.tone = tone
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            HStack(spacing: Spacing.step6) {
                switch tone {
                case .quiet: EmptyView()
                case .working: ProgressView().controlSize(.mini)
                case .needsYou:
                    Circle().fill(DesignColor.attention)
                        .frame(width: PartSize.statusDot, height: PartSize.statusDot)
                }
                text
                    .foregroundStyle(tone == .needsYou ? DesignColor.needsYou : DesignColor.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            if let detail {
                detail
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.textSecondary)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Where an ``OwnerTable`` draws a row's buttons.
public enum OwnerActionRoom: Sendable, Equatable {
    /// The rows have no buttons.
    case none
    /// A strip this wide at every row's end, kept whether or not a row shows its buttons: ``PartSize/tableActions``,
    /// ``PartSize/tableTwoActions`` or ``PartSize/tableMore``.
    case reserved(CGFloat)
    /// Over the last column, only on the row that shows them, which hides that row's last cell meanwhile. For one small
    /// button that fits the last column, such as a job's Run Now, so no room is kept while it is hidden.
    case overLastColumn

    /// The width kept at every row's end.
    var reservedWidth: CGFloat {
        if case .reserved(let width) = self { width } else { 0 }
    }
}

/// Which columns of an ``OwnerTable`` are shown in a width.
enum OwnerTableLayout {
    /// Whether each column is shown, in the order of `widths`, in `available` width.
    ///
    /// The name column is not in `widths`, so it is never dropped. Its room is what is left of `available` after the row's
    /// `inset` on both sides, the `reserved` room for its buttons and the columns shown, beyond its `nameBase`. While that
    /// room is negative the column with the lowest priority is dropped (of equals, the one further right), until the name
    /// has its base or no column is left to drop.
    static func shown(
        widths: [CGFloat], priorities: [Int], inset: CGFloat, reserved: CGFloat, available: CGFloat, nameBase: CGFloat
    ) -> [Bool] {
        var shown = Array(repeating: true, count: widths.count)
        func nameRoom() -> CGFloat {
            let columns = zip(widths, shown).reduce(CGFloat(0)) { $0 + ($1.1 ? $1.0 : 0) }
            return available - inset - reserved - columns - nameBase
        }
        let dropOrder = widths.indices.sorted { lhs, rhs in
            priorities[lhs] != priorities[rhs] ? priorities[lhs] < priorities[rhs] : lhs > rhs
        }
        for index in dropOrder where nameRoom() < 0 {
            shown[index] = false
        }
        return shown
    }
}

/// A table of Your Marfa's pages: a name column that takes the room left, then columns at fixed widths.
///
/// It is a stack of rows rather than a SwiftUI `Table`, because a row under the pointer, or the selected row from the
/// keyboard, takes the row fill and shows its own buttons at its end (see ``OwnerActionRoom``), which `Table` does not
/// draw on macOS. The arrow keys move the selection. Columns drop as the table narrows (see ``OwnerColumn``). A row's name can carry a
/// quiet note after it and a second line under it, which wraps, and each row can have a context menu.
public struct OwnerTable<Row: Identifiable, Title: View, Cell: View, Actions: View, RowMenu: View>: View
where Row.ID: Hashable {
    @Binding private var selection: Row.ID?
    @State private var hovered: Row.ID?
    @State private var width: CGFloat?
    @Environment(\.interfaceTextSize) private var textSize
    private let nameTitle: Text
    private let columns: [OwnerColumn]
    private let rows: [Row]
    private let actionRoom: OwnerActionRoom
    private let showsActionsAlways: Bool
    private let nameMinimum: CGFloat
    private let title: (Row) -> Title
    private let note: (Row) -> Text?
    private let detail: (Row) -> Text?
    private let cell: (Row, Int) -> Cell
    private let actions: (Row) -> Actions
    private let menu: (Row) -> RowMenu

    /// - Parameters:
    ///   - nameTitle: The name column's label.
    ///   - columns: The columns after the name.
    ///   - rows: The rows, in order.
    ///   - selection: The row the keyboard has selected.
    ///   - actionRoom: Where a row's buttons are drawn, or `.none` when the rows have none.
    ///   - showsActionsAlways: Whether every row shows its buttons, as a More button is shown; otherwise only the row
    ///     under the pointer and the selected row do.
    ///   - nameMinimum: The least width of the name column before a column drops.
    ///   - title: The row's name.
    ///   - note: A quiet word after the name, such as "This app".
    ///   - detail: A quiet line under the name, which wraps.
    ///   - cell: A row's cell, by the column's index in `columns`: its words, or a control such as a pop-up.
    ///   - actions: The row's buttons.
    ///   - menu: The row's context menu.
    public init(
        nameTitle: Text, columns: [OwnerColumn], rows: [Row], selection: Binding<Row.ID?>,
        actionRoom: OwnerActionRoom = .none, showsActionsAlways: Bool = false,
        nameMinimum: CGFloat = PartSize.ownerNameBase,
        @ViewBuilder title: @escaping (Row) -> Title, note: @escaping (Row) -> Text? = { _ in nil },
        detail: @escaping (Row) -> Text? = { _ in nil }, @ViewBuilder cell: @escaping (Row, Int) -> Cell,
        @ViewBuilder actions: @escaping (Row) -> Actions, @ViewBuilder menu: @escaping (Row) -> RowMenu
    ) {
        self.nameTitle = nameTitle
        self.columns = columns
        self.rows = rows
        self._selection = selection
        self.actionRoom = actionRoom
        self.showsActionsAlways = showsActionsAlways
        self.nameMinimum = nameMinimum
        self.title = title
        self.note = note
        self.detail = detail
        self.cell = cell
        self.actions = actions
        self.menu = menu
    }

    /// Which columns show at the measured width; all of them until the width is known.
    ///
    /// The columns, the buttons' room and the name's base grow with the interface's text size, as the rows draw them.
    private var shownColumns: [Bool] {
        guard let width else { return Array(repeating: true, count: columns.count) }
        let scaled = { TextScale.points($0, textSize: textSize) }
        return OwnerTableLayout.shown(
            widths: columns.map { scaled($0.width) },
            priorities: columns.map(\.priority),
            inset: Spacing.textEdge * 2,
            reserved: scaled(actionRoom.reservedWidth),
            available: width,
            nameBase: scaled(nameMinimum))
    }

    public var body: some View {
        let shown = shownColumns
        VStack(alignment: .leading, spacing: 0) {
            header(shown: shown)
            Rectangle()
                .fill(DesignColor.line)
                .frame(height: Spacing.hairline)
            ForEach(rows) { row in
                rowView(row, shown: shown)
                Rectangle()
                    .fill(DesignColor.line)
                    .frame(height: Spacing.hairline)
            }
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            width = $0
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.upArrow) {
            move(by: -1)
            return .handled
        }
        .onKeyPress(.downArrow) {
            move(by: 1)
            return .handled
        }
    }

    private func header(shown: [Bool]) -> some View {
        HStack(spacing: 0) {
            nameTitle
                .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(columns.enumerated()), id: \.offset) { index, column in
                if shown[index] {
                    column.title
                        .padding(column.alignsTrailing ? .leading : .trailing, Spacing.step12)
                        .scaledFrame(width: column.width, alignment: column.alignsTrailing ? .trailing : .leading)
                }
            }
            if case .reserved(let width) = actionRoom {
                Color.clear.scaledFrame(width: width)
            }
        }
        .textStyle(.subheadline)
        .foregroundStyle(DesignColor.textSecondary)
        .padding(.horizontal, Spacing.textEdge)
        .padding(.vertical, Spacing.step8)
    }

    private func rowView(_ row: Row, shown: [Bool]) -> some View {
        let isSelected = selection == row.id
        let showsActions = showsActionsAlways || isSelected || hovered == row.id
        let lastShown = shown.lastIndex(of: true)
        let coversLast = showsActions && actionRoom == .overLastColumn && lastShown != nil
        // The colour is set on the words only: a bordered button builds its fill from the foreground style around it.
        return HStack(spacing: 0) {
            name(row)
                .foregroundStyle(DesignColor.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(columns.enumerated()), id: \.offset) { index, column in
                if shown[index] {
                    cell(row, index)
                        .foregroundStyle(DesignColor.text)
                        .figures(column.kind == .numeric)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(column.alignsTrailing ? .leading : .trailing, Spacing.step12)
                        .scaledFrame(width: column.width, alignment: column.alignsTrailing ? .trailing : .leading)
                        .opacity(coversLast && index == lastShown ? 0 : 1)
                }
            }
            if case .reserved(let width) = actionRoom {
                HStack(spacing: Spacing.step8) {
                    if showsActions {
                        actions(row)
                    }
                }
                .scaledFrame(width: width, alignment: .trailing)
            }
        }
        .overlay(alignment: .trailing) {
            if coversLast {
                HStack(spacing: Spacing.step8) { actions(row) }
            }
        }
        .textStyle(.body)
        .padding(.horizontal, Spacing.textEdge)
        .padding(.vertical, Spacing.step6)
        .scaledFrame(minHeight: RowHeight.compact)
        .contentShape(.rect)
        .rowFill(isSelected ? .selected : .none, isHovered: hovered == row.id, radius: Radius.row)
        .onHover { inside in
            if inside {
                hovered = row.id
            } else if hovered == row.id {
                hovered = nil
            }
        }
        .contextMenu { menu(row) }
    }

    /// The row's name with its note after it, and its second line under it.
    private func name(_ row: Row) -> some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.step12) {
                title(row)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let note = note(row) {
                    note
                        .foregroundStyle(DesignColor.textSecondary)
                        .lineLimit(1)
                }
            }
            if let detail = detail(row) {
                detail
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.trailing, Spacing.step12)
    }

    private func move(by step: Int) {
        guard !rows.isEmpty else { return }
        let current = rows.firstIndex { $0.id == selection }
        let next = current.map { min(max($0 + step, 0), rows.count - 1) } ?? (step > 0 ? 0 : rows.count - 1)
        selection = rows[next].id
    }
}

extension OwnerTable where RowMenu == EmptyView {
    /// Creates a table whose rows have no context menu.
    public init(
        nameTitle: Text, columns: [OwnerColumn], rows: [Row], selection: Binding<Row.ID?>,
        actionRoom: OwnerActionRoom = .none, showsActionsAlways: Bool = false,
        nameMinimum: CGFloat = PartSize.ownerNameBase,
        @ViewBuilder title: @escaping (Row) -> Title, note: @escaping (Row) -> Text? = { _ in nil },
        detail: @escaping (Row) -> Text? = { _ in nil }, @ViewBuilder cell: @escaping (Row, Int) -> Cell,
        @ViewBuilder actions: @escaping (Row) -> Actions
    ) {
        self.init(
            nameTitle: nameTitle, columns: columns, rows: rows, selection: selection, actionRoom: actionRoom,
            showsActionsAlways: showsActionsAlways, nameMinimum: nameMinimum, title: title, note: note,
            detail: detail, cell: cell, actions: actions, menu: { _ in EmptyView() })
    }
}

extension View {
    /// Monospaced digits for a column of figures and times.
    @ViewBuilder fileprivate func figures(_ isNumeric: Bool) -> some View {
        if isNumeric { monospacedDigit() } else { self }
    }
}

#if DEBUG
private struct OwnerTableGalleryRow: Identifiable {
    let id: String
    let name: String
    let note: String?
    let approved: String
    let version: String
    let key: String
    let host: String
    let needsYou: Bool
}

struct OwnerTableGallery: View {
    private let rows = [
        OwnerTableGalleryRow(
            id: "a", name: "Raindrop.io", note: "This app", approved: "Approved 3 Oct", version: "0.4.2",
            key: "Created", host: "Mac mini", needsYou: false),
        OwnerTableGalleryRow(
            id: "b", name: "Readwise", note: nil, approved: "Approved 12 Oct", version: "0.3.1", key: "In 5 days",
            host: "Mac mini", needsYou: true),
        OwnerTableGalleryRow(
            id: "c", name: "Google Calendar", note: nil, approved: "Approved 2 Nov", version: "0.1.6", key: "Created",
            host: "Mac mini", needsYou: false),
    ]

    var body: some View {
        OwnerTable(
            nameTitle: Text(verbatim: "Connector"),
            columns: [
                OwnerColumn(Text(verbatim: "Version"), width: ColumnWidth.narrowValue, priority: 2, kind: .numeric),
                OwnerColumn(Text(verbatim: "Key"), width: ColumnWidth.shortValue, priority: 1),
                OwnerColumn(Text(verbatim: "Runs On"), width: ColumnWidth.lastUsed, priority: 3, alignsTrailing: true),
            ],
            rows: rows, selection: .constant("b"), actionRoom: .reserved(PartSize.tableActions),
            title: { Text(verbatim: $0.name) }, note: { $0.note.map { Text(verbatim: $0) } },
            detail: { Text(verbatim: $0.approved) },
            cell: { row, index in
                switch index {
                case 0: OwnerCell(Text(verbatim: row.version))
                case 1: OwnerCell(Text(verbatim: row.key), tone: row.needsYou ? .needsYou : .quiet)
                default: OwnerCell(Text(verbatim: row.host), detail: Text(verbatim: "app.raindrop"))
                }
            },
            actions: { _ in
                CommandButton(.plain, isSmall: true, action: nothing) { Text(verbatim: "Rename") }
                CommandButton(.standard, isSmall: true, action: nothing) { Text(verbatim: "End") }
            }
        )
        .padding(.vertical, Spacing.step24)
        .frame(width: PageWidth.yourMarfaWide.rawValue)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") {
    OwnerTableGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    OwnerTableGallery().preferredColorScheme(.dark)
}
#endif
