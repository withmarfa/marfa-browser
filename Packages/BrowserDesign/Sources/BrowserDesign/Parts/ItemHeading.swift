import SwiftUI

/// An item's heading at the top of its page: its title in Large Title, and when it was edited under it.
///
/// The title is a plain text field the person types into, with no box, so the heading reads as it does when the item
/// is only read. A long title wraps to four lines. The line under it, such as "Edited today at 09:14", is Callout in
/// the quiet gray, 6 under the title. Put it at the top of a ``PageColumn`` of the reading width.
///
/// The heading only draws. Whatever owns the title saves it, registers the field with the app's list of unsaved text
/// and says what Return does.
public struct ItemHeading: View {
    private let title: Binding<String>
    private let placeholder: Text
    private let edited: Text?
    private let onSubmit: @MainActor () -> Void

    /// Creates a heading.
    ///
    /// - Parameters:
    ///   - title: The item's title.
    ///   - placeholder: What the field shows while the title is empty, such as Title.
    ///   - edited: When the item was edited, from `Words.edited(_:)`, or `nil` for an item not yet saved.
    ///   - onSubmit: What Return in the title does, such as moving to the item's text.
    public init(
        title: Binding<String>, placeholder: Text, edited: Text? = nil,
        onSubmit: @escaping @MainActor () -> Void = {}
    ) {
        self.title = title
        self.placeholder = placeholder
        self.edited = edited
        self.onSubmit = onSubmit
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step6) {
            TextField(text: title, prompt: placeholder, axis: .vertical) { placeholder }
                .textFieldStyle(.plain)
                .textStyle(.largeTitle)
                .foregroundStyle(DesignColor.text)
                .lineLimit(1...ItemHeading.titleLines)
                .onSubmit(onSubmit)
            if let edited {
                edited
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The most lines a title takes before it scrolls inside its field.
    static let titleLines = 4
}

#if DEBUG
struct ItemHeadingGallery: View {
    @State private var title = "Lisbon in May: what we decided"
    @State private var long = "A title long enough that it has to wrap onto a second line in the reading column"
    @State private var empty = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step32) {
            ItemHeading(
                title: $title, placeholder: Text(verbatim: "Title"), edited: Text(Words.edited("just now")))
            ItemHeading(
                title: $long, placeholder: Text(verbatim: "Title"), edited: Text(Words.edited("today at 09:14")))
            ItemHeading(title: $empty, placeholder: Text(verbatim: "Title"))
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
