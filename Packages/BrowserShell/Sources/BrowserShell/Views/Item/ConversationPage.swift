import BrowserCore
import BrowserDesign
import SwiftUI

/// A conversation's page: its title and its messages, oldest first, read from the conversation's messages table.
///
/// The page only reads. A message's text is shown as it is stored.
struct ConversationPage: View {
    let row: ItemRow
    let reader: any ItemReading
    let openItem: ((String) -> Void)?
    @State private var model = ConversationModel()

    // periphery:ignore - Equality compares each field, which tells SwiftUI when to run again.
    private struct ReadKey: Hashable {
        var itemID: String
        var updated: Date
    }

    var body: some View {
        PageContainer(.reading, top: .item) {
            ItemHeading(
                Text(verbatim: RowText.name(row)),
                line: ItemHeadingChoice(line: .edited(row.updated)).lineText().map { Text(verbatim: $0) }
            )
            .itemHeading(scrollsAwayAs: RowText.name(row))
            messages
                .padding(.top, Spacing.step24)
        }
        .task(id: ReadKey(itemID: row.id, updated: row.updated)) { await model.load(row.id, from: reader) }
    }

    @ViewBuilder private var messages: some View {
        switch model.state {
        case .loading:
            LoadingSpinner(Text(verbatim: Words.readingMessages.string))
        case .failed:
            EmptyState(
                Text(verbatim: Words.cantReadMessages.string), detail: Text(verbatim: Words.cantReadMessagesHint.string)
            )
        case .ready where model.messages.isEmpty:
            EmptyState(Text(verbatim: Words.noMessages.string), detail: Text(verbatim: Words.noMessagesHint.string))
        case .ready:
            LazyVStack(alignment: .leading, spacing: Spacing.step16) {
                ForEach(Array(model.messages.enumerated()), id: \.element.id) { index, message in
                    MessageRow(
                        message: message, previous: index > 0 ? model.messages[index - 1] : nil, openItem: openItem)
                }
                if model.hasMore {
                    Button(Words.showMoreMessages.string) { Task { await model.more(from: reader) } }
                        .disabled(model.isLoadingMore)
                }
            }
        }
    }
}

/// One message: who wrote it and when, what it says, and the file it carries.
struct MessageRow: View {
    let message: ConversationMessage
    let previous: ConversationMessage?
    let openItem: ((String) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step4) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.step8) {
                Text(verbatim: message.author).textStyle(.headline)
                if let sent = message.sentAt {
                    Text(verbatim: Self.time(of: sent, after: previous?.sentAt))
                        .textStyle(.callout)
                        .foregroundStyle(DesignColor.textSecondary)
                }
            }
            if let text = message.text, !text.isEmpty {
                Text(verbatim: text).textStyle(.body).textSelection(.enabled)
            }
            if let attachment = message.attachment {
                Button {
                    openItem?(attachment.id)
                } label: {
                    Label {
                        Text(verbatim: RowText.name(title: attachment.title))
                    } icon: {
                        Image(symbol: .paperclip)
                    }
                }
                .buttonStyle(.link)
                .disabled(openItem == nil)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// The time of a message alone when it follows one of the same day, the day and time otherwise.
    static func time(of sent: Date, after earlier: Date?, calendar: Calendar = .current) -> String {
        if let earlier, calendar.isDate(sent, inSameDayAs: earlier) {
            return sent.formatted(.dateTime.hour().minute())
        }
        return ItemFacts.when(sent)
    }
}
