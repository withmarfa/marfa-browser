import SwiftUI

/// How a column's words are set: plain words, or figures and times, which take monospaced digits.
public enum OwnerColumnKind: Sendable {
    case text
    case numeric
}

/// One column after the name in an ``OwnerTable``.
///
/// Its width is fixed. In a narrow table it is dropped before the name column gets narrower than 320: the column with
/// the lowest `priority` goes first, and of equals the one further right.
public struct OwnerColumn {
    let title: Text
    let width: CGFloat
    let priority: Int
    let kind: OwnerColumnKind
    let alignsTrailing: Bool

    /// - Parameters:
    ///   - title: The column's label, in the subheadline style.
    ///   - width: The column's width.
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

/// Which columns of an ``OwnerTable`` are shown in a width.
enum OwnerTableLayout {
    /// Whether each column is shown, in the order of `widths`, in `available` width.
    ///
    /// Every column is shown while the name column keeps `nameMinimum` or more. Otherwise the column with the lowest
    /// priority is dropped (of equals, the one further right), until the name column has its minimum or no column is
    /// left to drop. `reserved` is the room kept at the row's end for its buttons.
    static func shown(
        widths: [CGFloat], priorities: [Int], reserved: CGFloat, available: CGFloat, nameMinimum: CGFloat
    ) -> [Bool] {
        var shown = Array(repeating: true, count: widths.count)
        func nameWidth() -> CGFloat {
            let columns = zip(widths, shown).reduce(CGFloat(0)) { $0 + ($1.1 ? $1.0 : 0) }
            return available - reserved - columns
        }
        let dropOrder = widths.indices.sorted { lhs, rhs in
            priorities[lhs] != priorities[rhs] ? priorities[lhs] < priorities[rhs] : lhs > rhs
        }
        for index in dropOrder where nameWidth() < nameMinimum {
            shown[index] = false
        }
        return shown
    }
}

/// A table of Your Marfa's pages: a name column that takes the room left, then columns at fixed widths.
///
/// It is a stack of rows rather than a SwiftUI `Table`, because a row under the pointer, or the selected row from the
/// keyboard, takes the row fill and shows its own buttons at its end, which `Table` does not draw on macOS. The
/// arrow keys move the selection. Columns drop as the table narrows (see ``OwnerColumn``), and the name column keeps
/// at least 320.
public struct OwnerTable<Row: Identifiable, Title: View, Cell: View, Actions: View>: View where Row.ID: Hashable {
    @Binding private var selection: Row.ID?
    @State private var hovered: Row.ID?
    @State private var width: CGFloat?
    private let nameTitle: Text
    private let columns: [OwnerColumn]
    private let rows: [Row]
    private let actionsWidth: CGFloat
    private let title: (Row) -> Title
    private let cell: (Row, Int) -> Cell
    private let actions: (Row) -> Actions

    /// - Parameters:
    ///   - nameTitle: The name column's label.
    ///   - columns: The columns after the name.
    ///   - rows: The rows, in order.
    ///   - selection: The row the keyboard has selected.
    ///   - actionsWidth: The room kept at the row's end for its buttons: ``PartSize/tableActions`` when the rows have
    ///     any, 0 when they have none.
    ///   - title: The row's name, and any line under it.
    ///   - cell: A row's cell, by the column's index in `columns`: its words, or a control such as a pop-up.
    ///   - actions: The row's buttons, shown while the pointer is over the row or the keyboard has selected it.
    public init(
        nameTitle: Text, columns: [OwnerColumn], rows: [Row], selection: Binding<Row.ID?>,
        actionsWidth: CGFloat = 0, @ViewBuilder title: @escaping (Row) -> Title,
        @ViewBuilder cell: @escaping (Row, Int) -> Cell,
        @ViewBuilder actions: @escaping (Row) -> Actions
    ) {
        self.nameTitle = nameTitle
        self.columns = columns
        self.rows = rows
        self._selection = selection
        self.actionsWidth = actionsWidth
        self.title = title
        self.cell = cell
        self.actions = actions
    }

    /// Which columns show at the measured width; all of them until the width is known.
    private var shownColumns: [Bool] {
        guard let width else { return Array(repeating: true, count: columns.count) }
        return OwnerTableLayout.shown(
            widths: columns.map(\.width),
            priorities: columns.map(\.priority),
            reserved: actionsWidth,
            available: width,
            nameMinimum: PartSize.nameMinimum)
    }

    public var body: some View {
        let shown = shownColumns
        VStack(alignment: .leading, spacing: 0) {
            header(shown: shown)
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
                        .scaledFrame(width: column.width, alignment: column.alignsTrailing ? .trailing : .leading)
                }
            }
            if actionsWidth > 0 {
                Color.clear.scaledFrame(width: actionsWidth)
            }
        }
        .textStyle(.subheadline)
        .foregroundStyle(DesignColor.textSecondary)
        .padding(.horizontal, Spacing.textEdge)
        .padding(.vertical, Spacing.step8)
    }

    private func rowView(_ row: Row, shown: [Bool]) -> some View {
        let isSelected = selection == row.id
        let showsActions = isSelected || hovered == row.id
        return HStack(spacing: 0) {
            title(row)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(columns.enumerated()), id: \.offset) { index, column in
                if shown[index] {
                    cell(row, index)
                        .figures(column.kind == .numeric)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .scaledFrame(width: column.width, alignment: column.alignsTrailing ? .trailing : .leading)
                }
            }
            if actionsWidth > 0 {
                HStack(spacing: Spacing.step8) {
                    if showsActions {
                        actions(row)
                    }
                }
                .scaledFrame(width: actionsWidth, alignment: .trailing)
            }
        }
        .textStyle(.body)
        .foregroundStyle(DesignColor.text)
        .padding(.horizontal, Spacing.textEdge)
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
    }

    private func move(by step: Int) {
        guard !rows.isEmpty else { return }
        let current = rows.firstIndex { $0.id == selection }
        let next = current.map { min(max($0 + step, 0), rows.count - 1) } ?? (step > 0 ? 0 : rows.count - 1)
        selection = rows[next].id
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
    let version: String
    let key: String
    let host: String
}

struct OwnerTableGallery: View {
    private let rows = [
        OwnerTableGalleryRow(id: "a", name: "Raindrop.io", version: "0.4.2", key: "Created", host: "Mac mini"),
        OwnerTableGalleryRow(id: "b", name: "Readwise", version: "0.3.1", key: "Created", host: "Mac mini"),
        OwnerTableGalleryRow(id: "c", name: "Google Calendar", version: "0.1.6", key: "Created", host: "Mac mini"),
        OwnerTableGalleryRow(id: "d", name: "Todoist", version: "0.2.0", key: "Created", host: "Mac mini"),
    ]

    var body: some View {
        OwnerTable(
            nameTitle: Text(verbatim: "Connector"),
            columns: [
                OwnerColumn(Text(verbatim: "Version"), width: 112, priority: 2, kind: .numeric),
                OwnerColumn(Text(verbatim: "Key"), width: 120, priority: 1),
                OwnerColumn(Text(verbatim: "Runs On"), width: 160, priority: 3, alignsTrailing: true),
            ],
            rows: rows, selection: .constant(nil), actionsWidth: PartSize.tableActions,
            title: { Text(verbatim: $0.name) },
            cell: { row, index in
                switch index {
                case 0: Text(verbatim: row.version)
                case 1: Text(verbatim: row.key)
                default: Text(verbatim: row.host)
                }
            },
            actions: { _ in
                CommandButton(.run, isSmall: true, action: nothing)
                CommandButton(.extend, isSmall: true, action: nothing)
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
