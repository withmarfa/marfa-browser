import SwiftUI

/// A page's head in Your Marfa: where you are, a view before the title, the title with its count, quiet facts under
/// it, one sentence, and the page's buttons at the right.
///
/// From the top, when there is a crumb: its names with a small chevron between them, 48 under the sheet's top. Then the
/// title row, built on ``PageTitle``, with its count on the title's baseline and a quiet word after the count. The
/// facts sit 2 under the title, 12 apart. The sentence follows, 8 under the facts or the title. The head ends at its
/// last line, so the page's own `Spacing.section` is the only gap under it. The buttons are 8 apart, the main one last,
/// each 28 high, and end 12 in, on the text edge the rows' buttons under them end on: every group of Your Marfa is
/// boxed, so its row buttons sit inside the box and the head's must line up with them.
public struct MarfaHead<Leading: View, Controls: View>: View {
    private let crumb: [Text]
    private let crumbAction: (@MainActor () -> Void)?
    private let title: Text
    private let count: Text?
    private let note: Text?
    private let facts: [Text]
    private let lead: Text?
    private let leading: Leading
    private let controls: Controls

    /// Creates the head.
    ///
    /// - Parameters:
    ///   - title: The page's name.
    ///   - crumb: Where the page is, from the first name to the last, which is the page's own. Empty for a page
    ///     that is not one step in.
    ///   - count: How many the page holds, such as "31".
    ///   - note: A quiet word after the count, such as "items".
    ///   - facts: Quiet facts under the title, such as the server's address and its version.
    ///   - lead: One sentence saying what the page is.
    ///   - leading: What comes before the title: a ``Tile`` of the large size, or the Marfa mark.
    ///   - controls: The page's buttons, at the right of the title.
    public init(
        _ title: Text, crumb: [Text] = [], crumbAction: (@MainActor () -> Void)? = nil, count: Text? = nil,
        note: Text? = nil, facts: [Text] = [],
        lead: Text? = nil, @ViewBuilder leading: () -> Leading, @ViewBuilder controls: () -> Controls
    ) {
        self.title = title
        self.crumb = crumb
        self.crumbAction = crumbAction
        self.count = count
        self.note = note
        self.facts = facts
        self.lead = lead
        self.leading = leading()
        self.controls = controls()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !crumb.isEmpty {
                PageCrumb(names: crumb, action: crumbAction)
            }
            PageTitle(
                title, count: count, note: note, detail: factsLine,
                topSpace: crumb.isEmpty ? Spacing.step48 : 0,
                bottomSpace: lead == nil ? 0 : Spacing.step8,
                icon: { leading },
                controls: { HStack(spacing: Spacing.step8) { controls }.padding(.trailing, Spacing.textEdge) })
            if let lead {
                lead
                    .textStyle(.body)
                    .foregroundStyle(DesignColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Spacing.textEdge)
            }
        }
    }

    /// The quiet facts as one line under the title, beside any leading view, spaced as the canvas spaces them.
    private var factsLine: Text? {
        guard let first = facts.first else { return nil }
        return facts.dropFirst().reduce(first) { line, fact in Text("\(line)\u{2003}\(fact)") }
    }
}

extension MarfaHead where Leading == EmptyView {
    /// Creates a head with nothing before its title.
    public init(
        _ title: Text, crumb: [Text] = [], crumbAction: (@MainActor () -> Void)? = nil, count: Text? = nil,
        note: Text? = nil, facts: [Text] = [], lead: Text? = nil, @ViewBuilder controls: () -> Controls
    ) {
        self.init(
            title, crumb: crumb, crumbAction: crumbAction, count: count, note: note, facts: facts, lead: lead,
            leading: { EmptyView() }, controls: controls)
    }
}

#if DEBUG
struct MarfaHeadGallery: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step32) {
            MarfaHead(
                Text(verbatim: "Types"),
                crumb: [Text(verbatim: "Your Marfa"), Text(verbatim: "Types")],
                count: Text(verbatim: "31"),
                controls: {
                    CommandButton(.new, symbol: .plus, action: nothing)
                })
            MarfaHead(
                Text(verbatim: "Mira’s Marfa"), count: nil,
                facts: [Text(verbatim: "mira.marfa.so"), Text(verbatim: "Marfa 0.0.133")],
                lead: Text(verbatim: "The Marfa behind the mark, what it holds and who gets in."),
                leading: { Tile(.server, large: true) },
                controls: {
                    CommandButton(.run, action: nothing)
                })
            MarfaHead(
                Text(verbatim: "Apple Reminders"),
                crumb: [Text(verbatim: "Plugins"), Text(verbatim: "Apple Reminders")],
                facts: [Text(verbatim: "Version 0.0.32"), Text(verbatim: "By WithMarfa")],
                leading: { Tile(.plugin, large: true) },
                controls: {
                    CommandButton(action: nothing) { Text(verbatim: "Run Now") }
                    CommandButton(action: nothing) { Text(verbatim: "Pause") }
                    CommandButton(role: .destructive, action: nothing) { Text(verbatim: "Remove") }
                })
            MarfaHead(
                Text(verbatim: "Plugins"), count: Text(verbatim: "6"), note: Text(verbatim: "installed"),
                leading: { Tile(.plugin, large: true) },
                controls: {
                    CommandButton(.add, symbol: .plus, action: nothing)
                    CommandButton(.done, .main, action: nothing)
                })
        }
        .frame(width: PageWidth.yourMarfa.rawValue)
        .padding(.bottom, Spacing.step24)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") {
    MarfaHeadGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    MarfaHeadGallery().preferredColorScheme(.dark)
}
#endif
