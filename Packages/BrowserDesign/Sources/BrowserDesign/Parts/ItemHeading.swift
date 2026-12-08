import SwiftUI

/// An item's heading at the top of its page: its title in Large Title, the line under it that says when the item was
/// edited, saved or recorded, and what the item adds under that line, such as a bookmark's link.
///
/// It has two forms. In the editable form the title is a plain text field the person types into, with no box, so the
/// heading reads as it does when the item is only read; in the read-only form it is text. A long title wraps to four
/// lines in the field and to as many as it needs as text. The line, such as "Edited today at 09:14", is Callout in the
/// quiet gray, 6 under the title, and the detail starts 16 under the line. Put it at the top of a ``PageColumn``, in
/// the column the item's text is read in.
///
/// The heading only draws. Whatever owns the title saves it, registers the field with the app's list of unsaved text
/// and says what Return does.
public struct ItemHeading<Detail: View>: View {
    private enum Title {
        case field(Binding<String>, placeholder: Text, onSubmit: @MainActor () -> Void)
        case text(Text)
    }

    private let title: Title
    private let line: Text?
    private let detail: Detail

    /// Creates a heading whose title the person can change.
    ///
    /// - Parameters:
    ///   - title: The item's title.
    ///   - placeholder: What the field shows while the title is empty, such as Title.
    ///   - line: When the item was edited or saved, from `Words.edited(_:)` or `Words.saved(_:)`, or `nil` for an
    ///     item with no saved time.
    ///   - onSubmit: What Return in the title does, such as moving to the item's text.
    ///   - detail: What shows under the line, such as a ``HeadingLink``.
    public init(
        title: Binding<String>, placeholder: Text, line: Text? = nil,
        onSubmit: @escaping @MainActor () -> Void = {}, @ViewBuilder detail: () -> Detail
    ) {
        self.title = .field(title, placeholder: placeholder, onSubmit: onSubmit)
        self.line = line
        self.detail = detail()
    }

    /// Creates a heading that is only read, for a page that cannot change its title, such as a recording's.
    ///
    /// - Parameters:
    ///   - title: The item's name.
    ///   - line: When the item was edited or recorded, from `Words.edited(_:)` or `Words.recorded(_:)`, or `nil` for
    ///     none.
    ///   - detail: What shows under the line.
    public init(_ title: Text, line: Text? = nil, @ViewBuilder detail: () -> Detail) {
        self.title = .text(title)
        self.line = line
        self.detail = detail()
    }

    public var body: some View {
        // A stack puts no space beside a part that draws nothing, so a heading with no detail ends at its line.
        VStack(alignment: .leading, spacing: Spacing.step16) {
            VStack(alignment: .leading, spacing: Spacing.step6) {
                titleView
                    .textStyle(.largeTitle)
                    .foregroundStyle(DesignColor.text)
                if let line {
                    line
                        .textStyle(.callout)
                        .foregroundStyle(DesignColor.textSecondary)
                }
            }
            detail
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var titleView: some View {
        switch title {
        case .field(let text, let placeholder, let onSubmit):
            TextField(text: text, prompt: placeholder, axis: .vertical) { placeholder }
                .textFieldStyle(.plain)
                .lineLimit(1...ItemHeadingLimit.titleLines)
                .onSubmit(onSubmit)
        case .text(let text):
            text
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

extension ItemHeading where Detail == EmptyView {
    /// Creates a heading whose title the person can change, with nothing under its line.
    ///
    /// - Parameters:
    ///   - title: The item's title.
    ///   - placeholder: What the field shows while the title is empty, such as Title.
    ///   - line: When the item was edited or saved, or `nil` for an item with no saved time.
    ///   - onSubmit: What Return in the title does, such as moving to the item's text.
    public init(
        title: Binding<String>, placeholder: Text, line: Text? = nil, onSubmit: @escaping @MainActor () -> Void = {}
    ) {
        self.init(title: title, placeholder: placeholder, line: line, onSubmit: onSubmit) { EmptyView() }
    }

    /// Creates a heading that is only read, with nothing under its line.
    ///
    /// - Parameters:
    ///   - title: The item's name.
    ///   - line: When the item was edited or recorded, or `nil` for none.
    public init(_ title: Text, line: Text? = nil) {
        self.init(title, line: line) { EmptyView() }
    }
}

/// How many lines the title field of an ``ItemHeading`` grows to.
enum ItemHeadingLimit {
    /// The most lines a title takes in its field before it scrolls inside the field.
    static let titleLines = 4
}

/// The link under a bookmark's heading: the link icon and the address without its scheme, in the accent, on one line.
///
/// It opens the address in the person's default browser. A long address is cut in its middle, so its site and its
/// end both show.
public struct HeadingLink: View {
    private let url: URL
    private let shown: String

    /// Creates the link.
    ///
    /// - Parameters:
    ///   - url: The address it opens.
    ///   - shown: The address as the page shows it, such as `carris.pt/en/tram-28`.
    public init(_ url: URL, shown: String) {
        self.url = url
        self.shown = shown
    }

    public var body: some View {
        Link(destination: url) {
            HStack(spacing: Spacing.step8) {
                SymbolIcon(.link, size: IconSize.smallButton)
                Text(verbatim: shown)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .textStyle(.body)
            .foregroundStyle(.accentText)
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: url.absoluteString))
    }
}

#if DEBUG
struct ItemHeadingGallery: View {
    @State private var title = "Lisbon in May: what we decided"
    @State private var long =
        "A title long enough that it has to wrap onto a second line, then a third and a fourth, in the reading column "
        + "of the page, which is as wide as the Editor settings say"
    @State private var word = "Donaudampfschifffahrtsgesellschaftskapitänswitwenrentenversicherungsanstalt"
    @State private var empty = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step32) {
            ItemHeading(
                title: $title, placeholder: Text(verbatim: "Title"), line: Text(Words.edited("today at 09:14")))
            ItemHeading(
                title: .constant("Tram 28: the full route"), placeholder: Text(verbatim: "Title"),
                line: Text(Words.saved("yesterday at 18:52"))
            ) {
                if let url = URL(string: "https://carris.pt/en/tram-28") {
                    HeadingLink(url, shown: "carris.pt/en/tram-28")
                }
            }
            ItemHeading(title: $long, placeholder: Text(verbatim: "Title"), line: Text(Words.edited("just now")))
            ItemHeading(title: $word, placeholder: Text(verbatim: "Title"))
            ItemHeading(title: $empty, placeholder: Text(verbatim: "Title"))
            ItemHeading(
                Text(verbatim: "Walk from Belém to Cais do Sodré"), line: Text(Words.recorded("yesterday at 11:48")))
        }
        .frame(width: PageWidth.reading.rawValue)
        .padding(Spacing.pageMargin)
        .padding(.top, Spacing.step8)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") {
    ItemHeadingGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    ItemHeadingGallery().preferredColorScheme(.dark)
}
#endif
