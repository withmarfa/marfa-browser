import AppKit
import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI

/// A list of items, one row each, drawn only for the rows on screen.
///
/// The list holds the number of rows and an index for each. A row reads its item from the listing when it appears, so a
/// list of 50,000 draws what fits and the margin the listing reads ahead. A day's heading is worked out from the row
/// and the one above it, so grouping reads nothing more.
struct ItemListView<Header: View>: View {
    let model: ShellModel
    let listing: any ItemListing
    @ViewBuilder let header: Header
    @FocusState private var focused: Bool

    var body: some View {
        let columns = RowColumns(model: model)
        ScrollViewReader { proxy in
            ScrollView {
                PageColumn {
                    header
                    if columns.showsLabels {
                        ColumnLabels(Text(DesignWords.columnName)) { columns.labels }
                    }
                    LazyVStack(spacing: 0) {
                        ForEach(0..<listing.count, id: \.self) { index in
                            RowSlot(model: model, listing: listing, index: index, columns: columns)
                                .id(index)
                        }
                    }
                }
                .padding(.bottom, Spacing.step48)
            }
            .focusable()
            .focused($focused)
            .focusedValue(\.shellListHasFocus, true)
            .focusEffectDisabled()
            .simultaneousGesture(TapGesture().onEnded { focused = true })
            .onKeyPress(phases: [.down, .repeat]) { press in
                guard let moved = ListKeys.handle(press, model: model) else { return .ignored }
                if let moved { proxy.scrollTo(moved) }
                return .handled
            }
            .onCommand(#selector(NSResponder.selectAll(_:))) { model.selectAll() }
            .takesFocusWhenFree($focused)
            .accessibilityLabel(Words.itemList)
        }
    }
}

/// What a key does in a list.
enum ListKeyAction: Equatable {
    case move(Int, extending: Bool)
    case open
    case quickLook
    case clearSelection
    case delete
    /// The key is the list's, and held down: it acts once for each press, so the repeat does nothing.
    case nothing
}

/// The keys a list answers.
@MainActor
enum ListKeys {
    /// What `key` does in a list, or `nil` when the list does not use it.
    ///
    /// Only the arrows repeat while held. Every other key acts once for each press, so a held Delete deletes once.
    static func action(for key: KeyEquivalent, shift: Bool, isRepeat: Bool) -> ListKeyAction? {
        let once: ListKeyAction
        switch key {
        case .upArrow: return .move(-1, extending: shift)
        case .downArrow: return .move(1, extending: shift)
        case .return: once = .open
        case .space: once = .quickLook
        case .escape: once = .clearSelection
        case .delete, .deleteForward: once = .delete
        default: return nil
        }
        return isRepeat ? .nothing : once
    }

    /// Acts on the key and returns where the selection moved to (`.some(nil)` when it did not move), or `nil` when the
    /// list does not use the key.
    static func handle(_ press: KeyPress, model: ShellModel) -> Int?? {
        let action = action(
            for: press.key, shift: press.modifiers.contains(.shift), isRepeat: press.phase == .repeat)
        switch action {
        case .move(let delta, let extending): return .some(model.moveSelection(by: delta, extending: extending))
        case .open: model.perform(.openItem)
        case .quickLook: model.perform(.quickLook)
        case .clearSelection: model.selection.clear()
        case .delete: model.perform(.moveToBin)
        case .nothing: break
        case nil: return nil
        }
        return .some(nil)
    }
}

/// The columns a list shows after the name, which follow the place and the person's choice.
@MainActor
struct RowColumns {
    enum Column: Hashable {
        case type
        case source
        case tier
        case count
        case deleted
        case time
    }

    let shown: [Column]
    let sort: SortChoice

    let showsLabels: Bool
    /// Whether rows sit under the heading of their day, so the date column need say only the time.
    private let isGrouped: Bool
    private let now: Date

    var isCompact: Bool { shown == [.time] }

    init(model: ShellModel) {
        sort = model.narrowing.sort
        isGrouped = model.layout.groupsByDay
        now = model.now()
        if model.isItemBesideList {
            shown = [.time]
        } else if model.place == .bin {
            shown = [.type, .deleted]
        } else if BarPlace(model.place) == .collections {
            shown = [.count, .time]
        } else {
            let chosen: [Column] = model.layout.columns.map {
                switch $0 {
                case .type: .type
                case .source: .source
                case .tier: .tier
                }
            }
            shown = chosen + [.time]
        }
        // The Bin always names its columns, because its two dates look alike.
        showsLabels = shown != [.time] && (model.layout.showsColumnLabels || model.place == .bin)
    }

    static func width(_ column: Column) -> CGFloat {
        switch column {
        case .type: ColumnWidth.type
        case .source: ColumnWidth.source
        case .tier: ColumnWidth.tier
        case .count: ColumnWidth.count
        case .deleted: ColumnWidth.date
        case .time: ColumnWidth.time
        }
    }

    static func alignment(_ column: Column) -> Alignment {
        switch column {
        case .count, .time: .trailing
        default: .leading
        }
    }

    /// The labels over the columns.
    @ViewBuilder var labels: some View {
        ForEach(shown, id: \.self) { column in
            ListCell(width: Self.width(column), alignment: Self.alignment(column)) {
                switch column {
                case .type: Text(verbatim: Words.columnName(.type))
                case .source: Text(verbatim: Words.columnName(.source))
                case .tier: Text(DesignWords.columnTier)
                case .count: Text(verbatim: Words.items)
                case .deleted: Text(DesignWords.columnDeleted)
                case .time: Text(verbatim: Words.dateColumn(sort))
                }
            }
        }
    }

    /// The date column: only the time of day under the heading of a day, and the date under Earlier.
    private func time(_ date: Date) -> String {
        guard isGrouped, DayGroup(date, now: now) != .earlier else { return ShellDates.when(date, now: now) }
        return ShellDates.timeOfDay(date)
    }

    /// The row's columns.
    @ViewBuilder func cells(_ row: ItemRow, names: TypeNames) -> some View {
        ForEach(shown, id: \.self) { column in
            ListCell(width: Self.width(column), alignment: Self.alignment(column)) {
                switch column {
                case .type: Text(verbatim: names.label(row.type))
                case .source: Text(verbatim: RowText.source(row) ?? "")
                case .tier:
                    if let name = RowText.tier(row.tier) {
                        TierLabel(Text(verbatim: name), isFeed: row.tier == .feed)
                    }
                case .count:
                    if let count = row.childCount { Text(count, format: .number) }
                case .deleted: Text(verbatim: time(row.updated))
                case .time: Text(verbatim: time(RowText.date(of: row, sort: sort)))
                }
            }
        }
    }
}

/// One row's place in the list: its day's heading when it starts one, then the row once it is read, and a blank of the
/// same height until then.
private struct RowSlot: View {
    let model: ShellModel
    let listing: any ItemListing
    let index: Int
    let columns: RowColumns

    var body: some View {
        VStack(spacing: 0) {
            if let group = model.dayGroup(startingAt: index, in: listing) {
                GroupHeading(Text(verbatim: Words.dayHeading(group)), isFirst: index == 0)
            }
            if let row = listing.row(at: index) {
                ItemRowView(model: model, row: row, index: index, columns: columns)
            } else {
                Color.clear.frame(height: RowHeight.list)
            }
        }
        .onAppear { model.rowAppeared(index) }
        .onDisappear { model.rowDisappeared(index) }
    }
}

/// An item as one row: its type's icon, its name, then the columns the list shows.
struct ItemRowView: View {
    let model: ShellModel
    let row: ItemRow
    let index: Int
    let columns: RowColumns

    var body: some View {
        let selected = model.selection.contains(row.id)
        let names = model.typeNames
        ListRow(highlight: highlight(selected: selected)) {
            ItemTypeIcon(type: row.type, names: names)
        } name: {
            HStack(spacing: Spacing.step8) {
                RowName(Text(verbatim: RowText.name(row)))
                if row.state != .active, model.place != .bin {
                    TierLabel(Text(verbatim: Words.stateName(row.state)), isFeed: false)
                }
            }
        } columns: {
            columns.cells(row, names: names)
        }
        .onTapGesture(count: 2) {
            model.click(index, command: false, shift: false)
            model.openRow(at: index)
        }
        .onTapGesture {
            let flags = NSApp.currentEvent?.modifierFlags ?? []
            model.click(index, command: flags.contains(.command), shift: flags.contains(.shift))
        }
        .modifier(RowDrag(model: model, row: row))
        .contextMenu { RowMenu(model: model, row: row, index: index) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func highlight(selected: Bool) -> RowHighlight {
        if selected { return .selected }
        return model.navigation.openItemID == row.id ? .current : .none
    }
}

/// A type's icon in its family's color, from what the shell knows of the type.
struct ItemTypeIcon: View {
    let type: String
    let names: TypeNames
    var size: CGFloat = PartSize.icon

    var body: some View {
        TypeIcon(names.entry(type)?.icon, family: names.family(type), size: size)
    }
}

/// Lets a row of a file item be dragged out as its file.
private struct RowDrag: ViewModifier {
    let model: ShellModel
    let row: ItemRow

    func body(content: Content) -> some View {
        if model.typeNames.isFile(row.type) {
            content.draggable(ItemFileTransfer(itemID: row.id, backend: model.backend))
        } else {
            content
        }
    }
}

/// The menu of a row or a card, as the Mac draws it, with no shortcuts shown.
struct RowMenu: View {
    let model: ShellModel
    let row: ItemRow
    let index: Int

    var body: some View {
        if row.state == .trashed {
            Button(DesignWords.restore.text) { act(.putBack) }
            Divider()
            Button(DesignWords.delete.text, role: .destructive) { act(.moveToBin) }
        } else {
            Button(DesignWords.open.text) { act(.openItem) }
            Button(DesignWords.openBesideTheList.text) { model.open(row.id, as: .besideList) }
            Button(DesignWords.openInNewWindow.text) { act(.openInNewWindow) }
            if model.typeNames.isFile(row.type) {
                Button(BrowserCommand.quickLook.title) { act(.quickLook) }
            }
            Divider()
            Button(isFavourite ? DesignWords.removeFromFavourites.text : DesignWords.addToFavourites.text) {
                let change: ItemAction =
                    isFavourite ? .removeTag(ShellModel.favouriteTag) : .addTag(ShellModel.favouriteTag)
                Task { await model.apply(change, to: targets) }
            }
            if row.tier == .feed {
                Button(DesignWords.moveToLibrary.text) { act(.keepInLibrary) }
            } else {
                Button(DesignWords.moveToFeed.text) { act(.moveToFeed) }
            }
            Button(DesignWords.addTagCommand.text) { act(.addTag) }
            Divider()
            if let link = model.shareLink(of: row.id) {
                ShareLink(item: link) { Text(Words.share) }
            }
            Button(DesignWords.copyLink.text) { act(.copyLink) }
            Divider()
            Button(row.state == .archived ? BrowserCommand.unarchive.title : DesignWords.archive.string) {
                act(row.state == .archived ? .unarchive : .archive)
            }
            Button(DesignWords.moveToBin.text, role: .destructive) { act(.moveToBin) }
        }
    }

    private var isFavourite: Bool { model.isFavourite(row.id) }

    /// The items the menu acts on: the selection when the row is part of it, else the row alone.
    private var targets: [String] {
        model.selection.contains(row.id) ? model.targets : [row.id]
    }

    /// Runs the command on this row, or on the selection when the row is part of it.
    private func act(_ command: BrowserCommand) {
        if !model.selection.contains(row.id) { model.selection.select(only: row.id, at: index) }
        model.perform(command)
    }
}
