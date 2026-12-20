import BrowserCore
import BrowserDesign
import SwiftUI

/// A table's page: its title and description, then its rows under the columns it names, in the system's table, read a
/// page at a time.
///
/// The page only reads. A cell shows its value as the table's card does. A table in the Bin reads no rows: the
/// Marfa gives none until it is restored.
struct TableItemPage: View {
    let row: ItemRow
    let inBin: Bool
    let reader: any ItemReading
    let forms: any ItemMaking
    @State private var model = TableModel()
    @State private var description = BinnedTextModel()

    // periphery:ignore - Equality compares each field, which tells SwiftUI when to run again.
    private struct ReadKey: Hashable {
        var itemID: String
        var updated: Date
    }

    var body: some View {
        let key = ReadKey(itemID: row.id, updated: row.updated)
        PageContainer(.list, top: .item) {
            ItemHeading(
                Text(verbatim: RowText.name(row)),
                line: ItemHeadingChoice(line: .edited(row.updated)).lineText().map { Text(verbatim: $0) }
            )
            if case .text(let text?) = description.state, !text.isEmpty {
                Text(verbatim: text)
                    .textStyle(.body)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, Spacing.step16)
            }
        } scrolling: {
            PageColumn(.list) { rows }
                .padding(.vertical, Spacing.step24)
        }
        .task(id: key) { if !inBin { await model.load(row.id, from: reader) } }
        .task(id: key) { await description.read(row.id, type: row.type, forms: forms, reader: reader) }
    }

    /// What the page shows under its heading.
    enum Shown: Equatable {
        case reading, inBin, cantRead, noColumns, noRows, rows
    }

    static func shown(inBin: Bool, model: TableModel) -> Shown {
        if inBin { return .inBin }
        switch model.state {
        case .loading: return .reading
        case .failed: return .cantRead
        case .ready where model.columns.isEmpty: return .noColumns
        case .ready where model.rows.isEmpty: return .noRows
        case .ready: return .rows
        }
    }

    @ViewBuilder private var rows: some View {
        switch Self.shown(inBin: inBin, model: model) {
        case .reading:
            LoadingSpinner(Text(verbatim: Words.readingRows.string))
        case .inBin:
            EmptyState(
                Text(verbatim: Words.cantReadRows.string), detail: Text(verbatim: Words.rowsShowWhenRestored.string))
        case .cantRead:
            EmptyState(Text(verbatim: Words.cantReadRows.string), detail: Text(verbatim: Words.cantReadRowsHint.string))
        case .noColumns:
            EmptyState(Text(verbatim: Words.noColumns.string), detail: Text(verbatim: Words.noColumnsHint.string))
        case .noRows:
            EmptyState(Text(verbatim: Words.noRows.string), detail: Text(verbatim: Words.noRowsHint.string))
        case .rows:
            VStack(alignment: .leading, spacing: Spacing.step12) {
                Table(model.rows) {
                    TableColumnForEach(Array(model.columns.enumerated()), id: \.offset) { index, column in
                        TableColumn(Text(verbatim: column.name)) { (row: TablePage.Row) in
                            Text(verbatim: Self.words(in: row, at: index))
                                .textStyle(.body)
                                .frame(maxWidth: .infinity, alignment: column.isNumber ? .trailing : .leading)
                        }
                    }
                }
                if model.hasMore {
                    CommandButton(isSmall: true, minimumWidth: 0) {
                        Task { await model.more(from: reader) }
                    } label: {
                        Text(verbatim: Words.showMoreRows.string)
                    }
                    .disabled(model.isLoadingMore)
                    .padding(.horizontal, Spacing.textEdge)
                }
            }
        }
    }

    /// The words of a row's cell in the column at `index`.
    ///
    /// A page read before the table named other columns can hold fewer cells.
    private static func words(in row: TablePage.Row, at index: Int) -> String {
        CardFaces.words(of: row.cells.indices.contains(index) ? row.cells[index] : .empty)
    }
}
