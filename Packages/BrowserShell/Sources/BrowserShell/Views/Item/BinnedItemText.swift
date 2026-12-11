import BrowserCore
import BrowserDesign
import SwiftUI

/// The title and text of an item opened in the Bin: drawn to be read and selected, never edited.
///
/// An item in the Bin has no editor, so this stands where the editor would. The text is shown as the item holds it,
/// in the system's text view, which scrolls by itself under the title.
struct BinnedItemText: View {
    let row: ItemRow
    /// The line under the title, such as "Edited today at 09:14".
    let line: String?
    let reader: any ItemReading
    let forms: any ItemMaking
    @State private var text = BinnedTextModel()

    // periphery:ignore - Equality compares each field, which tells SwiftUI when to run again.
    private struct ReadKey: Hashable {
        var itemID: String
        var updated: Date
    }

    var body: some View {
        PageContainer(.reading, top: .item) {
            ItemHeading(Text(verbatim: RowText.name(row)), line: line.map { Text(verbatim: $0) })
            switch text.state {
            case .notHere:
                Advice(Text(verbatim: Words.textShowsWhenRestored.string), symbol: .sync)
                    .padding(.top, Spacing.step24)
            case .unreadable:
                Advice(Text(verbatim: Words.cantReadText.string))
                    .padding(.top, Spacing.step24)
            case .reading, .text:
                EmptyView()
            }
        } scrolling: {
            if case .text(let body?) = text.state {
                PageColumn(.reading) {
                    BinnedTextView(text: body, label: Words.newItemText.string)
                }
                .padding(.vertical, Spacing.step24)
            }
        }
        .textSelection(.enabled)
        .task(id: ReadKey(itemID: row.id, updated: row.updated)) {
            await text.read(row.id, type: row.type, forms: forms, reader: reader)
        }
    }
}
