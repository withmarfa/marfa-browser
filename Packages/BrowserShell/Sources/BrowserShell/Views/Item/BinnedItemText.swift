import BrowserCore
import BrowserDesign
import SwiftUI

/// The title and text of an item opened in the Bin: drawn to be read and selected, never edited.
///
/// An item in the Bin has no editor, so this stands where the editor would. The text is shown as the item holds it.
struct BinnedItemText: View {
    let row: ItemRow
    /// The line under the title, such as "Edited today at 09:14".
    let line: String?
    let reader: any ItemReading
    let forms: any ItemMaking
    @State private var text = BinnedTextModel()

    private struct ReadKey: Hashable {
        var itemID: String
        var updated: Date
    }

    var body: some View {
        PageContainer(.reading, top: .item) {
            ItemHeading(Text(verbatim: RowText.name(row)), line: line.map { Text(verbatim: $0) })
            switch text.state {
            case .reading:
                EmptyView()
            case .text(let body):
                if let body {
                    Text(verbatim: body)
                        .textStyle(.reading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, Spacing.step24)
                }
            case .notHere:
                Advice(Text(verbatim: ItemWords.textShowsWhenRestored), symbol: .sync)
                    .padding(.top, Spacing.step24)
            case .unreadable:
                Advice(Text(verbatim: ItemWords.cantReadText))
                    .padding(.top, Spacing.step24)
            }
        } foot: {
            EmptyView()
        }
        .textSelection(.enabled)
        .task(id: ReadKey(itemID: row.id, updated: row.updated)) {
            await text.read(row.id, type: row.type, forms: forms, reader: reader)
        }
    }
}
