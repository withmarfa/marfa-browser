import SwiftUI

/// One type in the row above a list.
public struct TypeTab: Identifiable, Sendable {
    public var id: String
    /// The type's plural name, such as Bookmarks.
    public var name: String
    /// How many items of the type the list holds, or `nil` while it is not known, which shows no count.
    public var count: Int?

    public init(id: String, name: String, count: Int? = nil) {
        self.id = id
        self.name = name
        self.count = count
    }
}

/// The types above a list: their names with their counts, with More and Filter at the end.
///
/// The row is 52 high. Each type is a capsule 28 high with its words 12 in from each side and its count, in 13 point
/// and the quiet gray, 8 after the name on its baseline, with 2 between types. The type shown is gray, in primary
/// words; the others are quiet. With the keyboard, Tab reaches the row and the left and right arrows move between
/// types; Return or Space chooses the one that has focus. The row never wraps: the screen puts the types that do not
/// fit into `overflow`, which is the Mac's menu behind More. A type with no items is not shown.
public struct TypeTabs<Overflow: View>: View {
    private let tabs: [TypeTab]
    private let selection: Binding<TypeTab.ID>
    private let moreName: Words
    private let filterIsOn: Bool
    private let onFilter: (@MainActor () -> Void)?
    private let overflow: Overflow?
    @FocusState private var focus: TypeTab.ID?

    /// Creates the row, with More over a menu of the types that did not fit.
    ///
    /// - Parameters:
    ///   - tabs: The types that fit, in order.
    ///   - selection: The ID of the type shown.
    ///   - moreName: The name of More's tip: More Types, or More Views over views.
    ///   - filterIsOn: Whether filters show.
    ///   - onFilter: Shows or hides the filters. With `nil`, there is no Filter, as in an empty Marfa.
    ///   - overflow: The menu's items.
    public init(
        _ tabs: [TypeTab], selection: Binding<TypeTab.ID>, moreName: Words = .moreTypes, filterIsOn: Bool = false,
        onFilter: (@MainActor () -> Void)? = nil, @ViewBuilder overflow: () -> Overflow
    ) {
        self.tabs = tabs
        self.selection = selection
        self.moreName = moreName
        self.filterIsOn = filterIsOn
        self.onFilter = onFilter
        self.overflow = overflow()
    }

    /// The tab an arrow key moves to from `id`, or `nil` at either end of the row.
    static func neighbour(of id: TypeTab.ID, in ids: [TypeTab.ID], by delta: Int) -> TypeTab.ID? {
        guard let index = ids.firstIndex(of: id) else { return nil }
        let target = index + delta
        return ids.indices.contains(target) ? ids[target] : nil
    }

    public var body: some View {
        HStack(spacing: Spacing.tight) {
            ForEach(tabs) { tab in
                Button {
                    selection.wrappedValue = tab.id
                } label: {
                    HStack(alignment: .lastTextBaseline, spacing: Spacing.step8) {
                        Text(verbatim: tab.name)
                        if let count = tab.count {
                            Text(count, format: .number)
                                .monospacedDigit()
                                .foregroundStyle(DesignColor.textSecondary)
                        }
                    }
                }
                .buttonStyle(TypeTabStyle(isShown: selection.wrappedValue == tab.id))
                .accessibilityAddTraits(selection.wrappedValue == tab.id ? .isSelected : [])
                .focused($focus, equals: tab.id)
                .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
                    let delta = press.key == .rightArrow ? 1 : -1
                    guard let next = TypeTabs.neighbour(of: tab.id, in: tabs.map(\.id), by: delta) else {
                        return .handled
                    }
                    selection.wrappedValue = next
                    focus = next
                    return .handled
                }
            }
            if let overflow {
                IconMenu(.more, moreName) { overflow }
            }
            Spacer(minLength: 0)
            if let onFilter {
                IconButton(.filter, .filter, isOn: filterIsOn, action: onFilter)
            }
        }
        .textStyle(.body)
        .frame(height: PartSize.tabRow)
    }
}

extension TypeTabs where Overflow == EmptyView {
    /// Creates the row with no More, because every type fits.
    public init(
        _ tabs: [TypeTab], selection: Binding<TypeTab.ID>, filterIsOn: Bool = false,
        onFilter: (@MainActor () -> Void)? = nil
    ) {
        self.tabs = tabs
        self.selection = selection
        self.moreName = .moreTypes
        self.filterIsOn = filterIsOn
        self.onFilter = onFilter
        self.overflow = nil
    }
}

/// The look of one type in the row of types.
struct TypeTabStyle: ButtonStyle {
    let isShown: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lineLimit(1)
            .foregroundStyle(isShown ? DesignColor.text : DesignColor.textSecondary)
            .padding(.horizontal, Spacing.textEdge)
            .frame(height: PartSize.control)
            .background(isShown || configuration.isPressed ? DesignColor.current : .clear, in: Capsule())
            .contentShape(Capsule())
    }
}

/// One filter on a list, with its remove button.
///
/// It is 24 high on the gray control fill, with its words 12 in and the cross 4 after them. A filter with a value
/// shows what it filters on and then the value in medium weight; a filter that is one word, such as Library, shows
/// only the word.
public struct FilterToken: View {
    private let label: Text?
    private let value: Text?
    private let onRemove: @MainActor () -> Void

    /// Creates a token.
    ///
    /// - Parameters:
    ///   - label: What the filter is on, such as Tagged. Leave it `nil` for a value alone.
    ///   - value: The value. Leave it `nil` for a filter that is one word, which goes in `label`.
    ///   - onRemove: Removes the filter.
    public init(label: Text? = nil, value: Text? = nil, onRemove: @escaping @MainActor () -> Void) {
        self.label = label
        self.value = value
        self.onRemove = onRemove
    }

    public var body: some View {
        HStack(spacing: Spacing.step4) {
            words
                .lineLimit(1)
            Button(action: onRemove) {
                SymbolIcon(.close, size: IconSize.tokenRemove, box: PartSize.icon)
                    .foregroundStyle(DesignColor.textSecondary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help(Text(Words.remove))
            .accessibilityLabel(Text(Words.remove))
        }
        .textStyle(.body)
        .foregroundStyle(DesignColor.text)
        .padding(.leading, Spacing.textEdge)
        .padding(.trailing, Spacing.step4)
        .frame(height: PartSize.smallControl)
        .background(DesignColor.controlFill, in: .rect(cornerRadius: Radius.input))
        .fixedSize()
    }

    private var words: Text {
        switch (label, value) {
        case (let label?, let value?): Text("\(label) \(value.fontWeight(.medium))")
        case (let label?, nil): label
        case (nil, let value?): value.fontWeight(.medium)
        case (nil, nil): Text(verbatim: "")
        }
    }
}

/// A list's filters under the types: tokens, a + to add one, and Save as View at the end.
///
/// The row is 40 high with its tokens 6 apart, and 12 below them. With no tokens, the + carries the words Add Filter
/// and there is no Save as View, which shows once a token does. The editor's popover points at the add button. Draw the
/// row only while filters show.
public struct FilterRow<Tokens: View, Editor: View>: View {
    private let hasFilters: Bool
    private let isEditing: Binding<Bool>
    private let onSave: (@MainActor () -> Void)?
    private let tokens: Tokens
    private let editor: Editor

    /// Creates the row.
    ///
    /// - Parameters:
    ///   - hasFilters: Whether at least one token is shown.
    ///   - isEditing: Whether the filter editor shows, from the add button.
    ///   - onSave: Saves the filters as a view. With `nil`, there is no Save as View.
    ///   - tokens: A ``FilterToken`` for each filter.
    ///   - editor: The filter editor's content.
    public init(
        hasFilters: Bool, isEditing: Binding<Bool>, onSave: (@MainActor () -> Void)? = nil,
        @ViewBuilder tokens: () -> Tokens, @ViewBuilder editor: () -> Editor
    ) {
        self.hasFilters = hasFilters
        self.isEditing = isEditing
        self.onSave = onSave
        self.tokens = tokens()
        self.editor = editor()
    }

    public var body: some View {
        HStack(spacing: Spacing.step6) {
            tokens
            // The popover sits on a container that stays while the button changes, so the first token does not close it.
            ZStack { addControl }
                .popover(isPresented: isEditing, arrowEdge: .bottom) {
                    editor.frame(width: PartSize.filterEditor)
                }
            Spacer(minLength: 0)
            if let onSave, hasFilters {
                CommandButton(.saveAsView, .plain, isSmall: true, minimumWidth: 0, action: onSave)
            }
        }
        .textStyle(.body)
        .padding(.bottom, Spacing.step12)
        .frame(height: PartSize.filterRow)
    }

    private var openEditor: @MainActor () -> Void { { isEditing.wrappedValue = true } }

    /// One button whose label changes, so focus stays on it when the first token appears.
    @ViewBuilder private var addControl: some View {
        Button(action: openEditor) {
            if hasFilters {
                SymbolIcon(.plus, size: IconButtonSize.small.iconSize)
                    .iconButtonFace(size: .small, isOn: false, tint: .quiet)
            } else {
                Label(.addFilter, symbol: .plus)
                    .foregroundStyle(DesignColor.textSecondary)
                    .frame(height: PartSize.smallControl)
            }
        }
        .buttonStyle(.borderless)
        .buttonBorderShape(hasFilters ? .circle : .capsule)
        .help(Text(Words.addFilter))
        .accessibilityLabel(Text(Words.addFilter))
    }
}

#if DEBUG
struct TypeTabsGallery: View {
    @State private var shown = "all"
    @State private var other = "bookmarks"
    private let tabs = [
        TypeTab(id: "all", name: Words.allTab.string, count: 4812), TypeTab(id: "notes", name: "Notes", count: 1204),
        TypeTab(id: "bookmarks", name: "Bookmarks", count: 540), TypeTab(id: "files", name: "Files", count: 468),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step24) {
            VStack(alignment: .leading, spacing: 0) {
                TypeTabs(tabs, selection: $shown, filterIsOn: true, onFilter: nothing) {
                    Button(Words.showAll.string, action: nothing)
                }
                FilterRow(hasFilters: true, isEditing: .constant(false), onSave: nothing) {
                    FilterToken(label: Text(Words.filterTagged), value: Text(verbatim: "travel"), onRemove: nothing)
                    FilterToken(label: Text(Words.library), onRemove: nothing)
                    FilterToken(
                        label: Text(Words.filterSource), value: Text(verbatim: "Marfa Browser"), onRemove: nothing)
                } editor: {
                    EmptyView()
                }
            }
            .frame(width: 640)
            TypeTabs(tabs, selection: $other, onFilter: nothing)
                .frame(width: 640)
            FilterRow(
                hasFilters: false, isEditing: .constant(false), onSave: nothing, tokens: { EmptyView() },
                editor: { EmptyView() }
            )
            .frame(width: 640)
            TypeTabs(Array(tabs.prefix(2)), selection: $shown)
                .frame(width: 640)
        }
        .padding(Spacing.step24)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") {
    TypeTabsGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    TypeTabsGallery().preferredColorScheme(.dark)
}
#endif
