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

    private struct ReadKey: Hashable {
        var itemID: String
        var updated: Date
    }

    var body: some View {
        ScrollView {
            PageColumn(.reading) {
                Text(verbatim: RowText.name(row))
                    .textStyle(.largeTitle)
                    .padding(.top, Spacing.step32)
                Text(verbatim: "\(ItemWords.edited) \(ItemFacts.when(row.updated))")
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.textSecondary)
                    .padding(.top, Spacing.step6)
                messages
                    .padding(.top, Spacing.step24)
                    .padding(.bottom, Spacing.step32)
            }
        }
        .task(id: ReadKey(itemID: row.id, updated: row.updated)) { await model.load(row.id, from: reader) }
    }

    @ViewBuilder private var messages: some View {
        switch model.state {
        case .loading:
            ProgressView(ItemWords.readingMessages).frame(maxWidth: .infinity)
        case .failed:
            ViewerProblem(title: ItemWords.cantReadMessages, hint: ItemWords.cantReadMessagesHint)
        case .ready where model.messages.isEmpty:
            ViewerProblem(title: ItemWords.noMessages, hint: ItemWords.noMessagesHint)
        case .ready:
            LazyVStack(alignment: .leading, spacing: Spacing.step16) {
                ForEach(Array(model.messages.enumerated()), id: \.element.id) { index, message in
                    MessageRow(
                        message: message, previous: index > 0 ? model.messages[index - 1] : nil, openItem: openItem)
                }
                if model.hasMore {
                    Button(ItemWords.showMoreMessages) { Task { await model.more(from: reader) } }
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
