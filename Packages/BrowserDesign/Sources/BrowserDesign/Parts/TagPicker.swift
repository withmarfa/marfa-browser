import SwiftUI

/// Whether the items have a tag, as the picker marks it.
public enum TagMark: Sendable, Hashable {
    /// None of the items has it.
    case off
    /// Every item has it: a tick.
    case on
    /// Some of the items have it: a dash.
    case some
}

/// One row of the tag picker.
public struct TagPickerRow: Identifiable, Sendable, Hashable {
    /// What a row does when chosen.
    public enum Kind: Sendable, Hashable {
        /// A tag that exists.
        case tag(name: String, count: Int?, mark: TagMark)
        /// A tag that does not exist yet, made from the words typed.
        case new(name: String)
        /// Lists every tag, not only the most used.
        case showAll
    }

    public var id: String
    public var kind: Kind

    public init(id: String, kind: Kind) {
        self.id = id
        self.kind = kind
    }
}

/// The tag picker: a search field over the tags, each a row that adds the tag or takes it off at once.
///
/// It holds no tags of its own, and stays open while the person chooses.
public struct TagPicker: View {
    /// Where the picker is drawn.
    public enum Placement: Sendable {
        /// In a popover: 260 wide, 8 in from the popover's edge.
        case popover
        /// In a sheet: as wide as the sheet's content, with the search field and the rows' fills on its edges.
        case sheet
    }

    private let placement: Placement
    private let placeholder: Text
    private let query: Binding<String>
    private let rows: [TagPickerRow]
    private let highlighted: String?
    private let newWords: @MainActor (String) -> Text
    private let showAllWords: Text
    private let problem: Text?
    private let onChoose: @MainActor (TagPickerRow) -> Void
    private let onMove: @MainActor (Int) -> Void
    private let onReturn: @MainActor () -> Void
    @FocusState private var isFocused: Bool

    /// Creates the picker.
    ///
    /// - Parameters:
    ///   - placeholder: What the search field says while it is empty.
    ///   - query: The words typed.
    ///   - rows: The rows, in order.
    ///   - highlighted: The ID of the row that Return chooses.
    ///   - newWords: The words of the row that makes a new tag, for the tag's name.
    ///   - showAllWords: The words of the row that lists every tag.
    ///   - problem: Why the last change was not kept, under the rows.
    ///   - onChoose: Adds a tag, takes it off, makes it, or lists every tag.
    ///   - onMove: Moves the highlight by one up or down.
    ///   - onReturn: Chooses the highlighted row.
    ///   - placement: Where the picker is drawn.
    public init(
        placeholder: Text, query: Binding<String>, rows: [TagPickerRow], highlighted: String?,
        newWords: @escaping @MainActor (String) -> Text, showAllWords: Text, problem: Text? = nil,
        onChoose: @escaping @MainActor (TagPickerRow) -> Void, onMove: @escaping @MainActor (Int) -> Void,
        onReturn: @escaping @MainActor () -> Void, placement: Placement = .popover
    ) {
        self.placement = placement
        self.placeholder = placeholder
        self.query = query
        self.rows = rows
        self.highlighted = highlighted
        self.newWords = newWords
        self.showAllWords = showAllWords
        self.problem = problem
        self.onChoose = onChoose
        self.onMove = onMove
        self.onReturn = onReturn
    }

    public var body: some View {
        placed(picker)
            .onAppear { isFocused = true }
    }

    @ViewBuilder private func placed(_ picker: some View) -> some View {
        switch placement {
        case .popover: picker.padding(Spacing.step8).scaledFrame(width: PartSize.tagPicker)
        case .sheet: picker.frame(maxWidth: .infinity)
        }
    }

    private var picker: some View {
        VStack(spacing: Spacing.step8) {
            HStack(spacing: Spacing.step6) {
                Image(symbol: .search).foregroundStyle(DesignColor.textSecondary)
                TextField(text: query) { placeholder }
                    .textFieldStyle(.plain)
                    .focused($isFocused)
                    .onSubmit(onReturn)
                    .onKeyPress(.upArrow) {
                        onMove(-1)
                        return .handled
                    }
                    .onKeyPress(.downArrow) {
                        onMove(1)
                        return .handled
                    }
            }
            .padding(.horizontal, Spacing.step8)
            .scaledFrame(height: PartSize.control)
            .background(DesignColor.controlFill, in: .rect(cornerRadius: Radius.label))
            let listed = rows.filter { !Self.isFooter($0) }
            let footer = rows.filter(Self.isFooter)
            VStack(spacing: 0) {
                if !listed.isEmpty {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(listed, content: button(for:))
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(.visible, axes: .vertical)
                    .scrollIndicatorsFlash(onAppear: true)
                    .scrollIndicatorsFlash(trigger: Self.scrolls(listed))
                    .scaledFrame(height: Self.rowsHeight(listed))
                }
                if !footer.isEmpty, !listed.isEmpty {
                    Divider().padding(.vertical, Spacing.step4)
                }
                ForEach(footer, content: button(for:))
            }
            if let problem {
                problem
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.destructive)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Spacing.step8)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func button(for row: TagPickerRow) -> some View {
        Button {
            onChoose(row)
        } label: {
            content(of: row)
                .scaledFrame(height: RowHeight.small)
                .padding(.horizontal, Spacing.step8)
                .background(
                    row.id == highlighted ? DesignColor.hover : Color.clear,
                    in: .rect(cornerRadius: Radius.label)
                )
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    /// The height of the tags' rows: their own, up to the most the picker shows before it scrolls.
    ///
    /// A scroll view has no height of its own in a popover sized by its content, so the rows are given theirs.
    static func rowsHeight(_ tags: [TagPickerRow]) -> CGFloat {
        min(CGFloat(tags.count) * RowHeight.small, PartSize.tagPickerRows)
    }

    /// Whether the tags' rows are more than the picker shows, so they scroll.
    static func scrolls(_ tags: [TagPickerRow]) -> Bool {
        CGFloat(tags.count) * RowHeight.small > PartSize.tagPickerRows
    }

    /// Whether a row sits under the tags, outside their scrolling, so it shows however many tags there are: Show All
    /// Tags and the new tag.
    static func isFooter(_ row: TagPickerRow) -> Bool {
        switch row.kind {
        case .tag: false
        case .new, .showAll: true
        }
    }

    @ViewBuilder private func content(of row: TagPickerRow) -> some View {
        switch row.kind {
        case .tag(let name, let count, let mark):
            HStack(spacing: Spacing.step8) {
                Image(symbol: .tag).foregroundStyle(DesignColor.textSecondary).scaledFrame(width: PartSize.icon)
                Text(verbatim: name).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                if let count {
                    Text(count, format: .number).monospacedDigit().foregroundStyle(DesignColor.textSecondary)
                }
                Group {
                    switch mark {
                    case .on: Image(symbol: .check).foregroundStyle(.tint)
                    case .some: Image(symbol: .minus).foregroundStyle(.tint)
                    case .off: Color.clear
                    }
                }
                .scaledFrame(width: PartSize.icon)
            }
        case .new(let name):
            HStack(spacing: Spacing.step8) {
                Image(symbol: .plus).foregroundStyle(DesignColor.textSecondary).scaledFrame(width: PartSize.icon)
                newWords(name).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
        case .showAll:
            HStack {
                showAllWords
                Spacer(minLength: 0)
            }
        }
    }
}

#if DEBUG
// periphery:ignore - its @State is read only through its `$` binding, which Periphery does not count
struct TagPickerGallery: View {
    @State private var query = ""

    private var rows: [TagPickerRow] {
        [
            .init(id: "lisbon-2027", kind: .tag(name: "lisbon-2027", count: 23, mark: .on)),
            .init(id: "travel", kind: .tag(name: "travel", count: 61, mark: .some)),
            .init(id: "reading", kind: .tag(name: "reading", count: 44, mark: .off)),
            .init(id: "all", kind: .showAll),
        ]
    }

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.step32) {
            TagPicker(
                placeholder: Text(verbatim: "Search or add a tag"), query: $query, rows: rows, highlighted: "reading",
                newWords: { Text(verbatim: "Add “\($0)” as a New Tag") }, showAllWords: Text(verbatim: "Show All Tags"),
                onChoose: { _ in }, onMove: { _ in }, onReturn: {}
            )
            .floatingSurface(in: RoundedRectangle(cornerRadius: Radius.float), shadow: .float)
            TagPicker(
                placeholder: Text(verbatim: "Search or add a tag"), query: .constant("azulejos"),
                rows: [.init(id: "new", kind: .new(name: "azulejos"))], highlighted: "new",
                newWords: { Text(verbatim: "Add “\($0)” as a New Tag") }, showAllWords: Text(verbatim: "Show All Tags"),
                onChoose: { _ in }, onMove: { _ in }, onReturn: {}
            )
            .floatingSurface(in: RoundedRectangle(cornerRadius: Radius.float), shadow: .float)
        }
        .padding(Spacing.step32)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") { TagPickerGallery().preferredColorScheme(.light) }
#Preview("Dark") { TagPickerGallery().preferredColorScheme(.dark) }
#endif
