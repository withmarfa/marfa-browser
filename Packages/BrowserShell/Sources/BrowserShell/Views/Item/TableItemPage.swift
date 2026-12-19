import BrowserCore
import BrowserDesign
import SwiftUI

/// A table's page: its title and description, then its rows under the columns it names, in the system's table, read a
/// page at a time.
///
/// The page only reads. A cell shows its value as the table's card does.
struct TableItemPage: View {
    let row: ItemRow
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
        .task(id: key) { await model.load(row.id, from: reader) }
        .task(id: key) { await description.read(row.id, type: row.type, forms: forms, reader: reader) }
    }

    @ViewBuilder private var rows: some View {
        switch model.state {
        case .loading:
            LoadingSpinner(Text(verbatim: Words.readingRows.string))
        case .failed:
            EmptyState(Text(verbatim: Words.cantReadRows.string), detail: Text(verbatim: Words.cantReadRowsHint.string))
        case .ready where model.columns.isEmpty:
            EmptyState(Text(verbatim: Words.noColumns.string), detail: Text(verbatim: Words.noColumnsHint.string))
        case .ready where model.rows.isEmpty:
            EmptyState(Text(verbatim: Words.noRows.string), detail: Text(verbatim: Words.noRowsHint.string))
        case .ready:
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
                    Button(Words.showMoreRows.string) { Task { await model.more(from: reader) } }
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
