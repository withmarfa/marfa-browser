import AppKit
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
/// The row is ``PartSize/tabRow`` high, with its capsules in the middle of it. Each type is a capsule
/// ``PartSize/control`` high with its name, then its count in the quiet gray on the name's baseline. The type shown is
/// gray, in primary words; the others are quiet. The row never wraps and never shortens a name: it
/// measures each type and shows as many as fit its width, with the type shown always among them, and the rest are the
/// Mac's menu behind More. With the keyboard, Tab reaches the row and the left and right arrows move between the types
/// shown. A type with no items is not shown.
public struct TypeTabs: View {
    private let tabs: [TypeTab]
    private let selection: Binding<TypeTab.ID>
    private let moreName: Words
    private let filterIsOn: Bool
    private let onFilter: (@MainActor () -> Void)?
    @FocusState private var hasFocus: Bool
    @Environment(\.interfaceTextSize) private var textSize

    /// Creates the row.
    ///
    /// - Parameters:
    ///   - tabs: Every type, in order. The ones that do not fit the width go behind More.
    ///   - selection: The ID of the type shown.
    ///   - moreName: The name of More's tip: More Types, or More Views over views.
    ///   - filterIsOn: Whether filters show.
    ///   - onFilter: Shows or hides the filters. With `nil`, there is no Filter, as in an empty Marfa.
    public init(
        _ tabs: [TypeTab], selection: Binding<TypeTab.ID>, moreName: Words = .moreTypes, filterIsOn: Bool = false,
        onFilter: (@MainActor () -> Void)? = nil
    ) {
        self.tabs = tabs
        self.selection = selection
        self.moreName = moreName
        self.filterIsOn = filterIsOn
        self.onFilter = onFilter
    }

    /// The tab an arrow key moves to from `id`, or `nil` at either end of the row.
    static func neighbour(of id: TypeTab.ID, in ids: [TypeTab.ID], by delta: Int) -> TypeTab.ID? {
        guard let index = ids.firstIndex(of: id) else { return nil }
        let target = index + delta
        return ids.indices.contains(target) ? ids[target] : nil
    }

    /// The positions of the tabs that fit in `available`, in order, given each tab's width.
    ///
    /// Everything shows when it all fits. Otherwise room is kept for More, the tabs are taken from the start while they
    /// fit, and the selected one takes the last place if it is not among them. The first tab always shows.
    static func fitting(widths: [CGFloat], selected: Int?, available: CGFloat, more: CGFloat) -> [Int] {
        let spacing = Spacing.tight
        func total(_ indices: [Int]) -> CGFloat {
            indices.reduce(0) { $0 + widths[$1] } + spacing * CGFloat(max(indices.count - 1, 0))
        }
        let all = Array(widths.indices)
        if total(all) <= available { return all }
        let room = available - more - spacing
        var shown: [Int] = []
        for index in all where total(shown + [index]) <= room { shown.append(index) }
        if let selected, !shown.contains(selected) {
            while !shown.isEmpty, total(shown + [selected]) > room { shown.removeLast() }
            shown.append(selected)
        }
        return shown.isEmpty ? Array(all.prefix(1)) : shown
    }

    /// How wide a tab is drawn: its name, its count after 8, and 12 in from each side.
    static func width(of tab: TypeTab, textSize: CGFloat = TextStyle.baseSize) -> CGFloat {
        let size = TextStyle.body.pointSize(textSize: textSize)
        let font = NSFont.systemFont(ofSize: size)
        var width = (tab.name as NSString).size(withAttributes: [.font: font]).width
        if let count = tab.count {
            let digits = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)
            width += Spacing.step8 + (count.formatted() as NSString).size(withAttributes: [.font: digits]).width
        }
        return ceil(width) + 2 * Spacing.textEdge + 2
    }

    public var body: some View {
        GeometryReader { geometry in
            let selected = tabs.firstIndex { $0.id == selection.wrappedValue }
            let reserved = onFilter == nil ? 0 : PartSize.control + Spacing.tight
            let shownIndices = TypeTabs.fitting(
                widths: tabs.map { TypeTabs.width(of: $0, textSize: textSize) }, selected: selected,
                available: geometry.size.width - reserved, more: PartSize.control)
            let shown = shownIndices.map { tabs[$0] }
            let hidden = tabs.indices.filter { !shownIndices.contains($0) }.map { tabs[$0] }
            HStack(spacing: Spacing.tight) {
                ForEach(shown) { tab in
                    Button {
                        selection.wrappedValue = tab.id
                        hasFocus = true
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
                }
                if !hidden.isEmpty {
                    IconMenu(.more, moreName) {
                        ForEach(hidden) { tab in
                            Button(tab.name) { selection.wrappedValue = tab.id }
                        }
                    }
                }
                Spacer(minLength: 0)
                if let onFilter {
                    IconButton(.filter, .filter, isOn: filterIsOn, action: onFilter)
                }
            }
            // The row takes the keyboard as a whole, so the arrows work after a click as well as after Tab. Its tabs and
            // Filter stay separate elements for VoiceOver.
            .accessibilityElement(children: .contain)
            .focusable()
            .focused($hasFocus)
            .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
                // Control and Option with an arrow are VoiceOver's keys, which move it on, so they are not the row's.
                guard press.modifiers.isDisjoint(with: [.control, .option, .command]) else { return .ignored }
                let delta = press.key == .rightArrow ? 1 : -1
                if let next = TypeTabs.neighbour(of: selection.wrappedValue, in: shown.map(\.id), by: delta) {
                    selection.wrappedValue = next
                }
                return .handled
            }
            // A geometry reader puts its content at its top, so the row centres the tabs in its height itself.
            .frame(height: geometry.size.height)
        }
        .textStyle(.body)
        .scaledFrame(height: PartSize.tabRow)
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
            .scaledFrame(height: PartSize.control)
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
    private let label: String?
    private let value: String?
    private let onRemove: @MainActor () -> Void

    /// Creates a token.
    ///
    /// - Parameters:
    ///   - label: What the filter is on, such as Tagged. Leave it `nil` for a value alone.
    ///   - value: The value. Leave it `nil` for a filter that is one word, which goes in `label`.
    ///   - onRemove: Removes the filter.
    public init(label: String? = nil, value: String? = nil, onRemove: @escaping @MainActor () -> Void) {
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
            .help(Text(Words.removeFilter))
            .accessibilityLabel(Text(Words.removeFilter))
            .accessibilityValue(Text(verbatim: message))
        }
        .textStyle(.body)
        .foregroundStyle(DesignColor.text)
        .padding(.leading, Spacing.textEdge)
        .padding(.trailing, Spacing.step4)
        .scaledFrame(height: PartSize.smallControl)
        .background(DesignColor.controlFill, in: .rect(cornerRadius: Radius.input))
        .fixedSize()
    }

    /// The label and the value as one message, with the value in medium weight, and its words as VoiceOver reads them.
    private var message: String {
        switch (label, value) {
        case (let label?, let value?): String(localized: Words.filterToken(label: label, value: value))
        case (let label?, nil): label
        case (nil, let value?): value
        case (nil, nil): ""
        }
    }

    private var words: some View {
        let message = message
        let range = value.flatMap { value in value.isEmpty ? nil : message.range(of: value, options: .backwards) }
        return HStack(spacing: 0) {
            if let value, let range {
                Text(verbatim: String(message[..<range.lowerBound]))
                Text(verbatim: value).fontWeight(.medium)
                Text(verbatim: String(message[range.upperBound...]))
            } else {
                Text(verbatim: message)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: message))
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
                .overlay(alignment: .leading) {
                    // The arrow points at the plus: the whole button once it is a plus alone, else its first glyph.
                    Color.clear
                        .scaledFrame(width: hasFilters ? PartSize.smallControl : Self.plusWidth)
                        .allowsHitTesting(false)
                        .popover(isPresented: isEditing, arrowEdge: .bottom) {
                            editor.scaledFrame(width: PartSize.filterEditor)
                        }
                }
            Spacer(minLength: 0)
            if let onSave, hasFilters {
                CommandButton(.saveAsView, .plain, isSmall: true, minimumWidth: 0, action: onSave)
            }
        }
        .textStyle(.body)
        .padding(.bottom, Spacing.step12)
        .scaledFrame(height: PartSize.filterRow)
    }

    /// The width of the plus before the words Add Filter.
    private static var plusWidth: CGFloat { 12 }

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
                    .scaledFrame(height: PartSize.smallControl)
            }
        }
        .buttonStyle(.borderless)
        .buttonBorderShape(hasFilters ? .circle : .capsule)
        .help(Text(Words.addFilter))
        .accessibilityLabel(Text(Words.addFilter))
    }
}

#if DEBUG
// periphery:ignore - its @State is read only through its `$` binding, which Periphery does not count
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
                TypeTabs(tabs, selection: $shown, filterIsOn: true, onFilter: nothing)
                FilterRow(hasFilters: true, isEditing: .constant(false), onSave: nothing) {
                    FilterToken(label: Words.filterTagged.string, value: "travel", onRemove: nothing)
                    FilterToken(label: Words.library.string, onRemove: nothing)
                    FilterToken(
                        label: Words.filterSource.string, value: "Marfa Browser", onRemove: nothing)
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
            TypeTabs(tabs, selection: $shown, filterIsOn: true, onFilter: nothing)
                .frame(width: 330)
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
