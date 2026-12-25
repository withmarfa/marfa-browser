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
    @Environment(\.appearsActive) private var appearsActive
    @State private var rowWidth: CGFloat?
    @State private var keyScroll: Task<Void, Never>?
    @Environment(\.interfaceTextSize) private var textSize

    var body: some View {
        let columns = RowColumns(model: model, rowWidth: rowWidth, textSize: textSize)
        ScrollViewReader { proxy in
            PageContainer {
                ListTop.marker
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
                .scrollTargetLayout()
                // The rows' own width, so a legacy scroller's width is not counted.
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.width
                } action: {
                    if $0 > 0, !model.placeIsHidden { rowWidth = $0 }
                }
            }
            .onScrollTargetVisibilityChange(idType: Int.self, threshold: ListViewport.seenThreshold) {
                model.page.rowsOnScreen(Set($0))
            }
            .focusable()
            .focused($focused)
            .focusedValue(\.shellListHasFocus, true)
            .focusEffectDisabled()
            .simultaneousGesture(TapGesture().onEnded { focused = true })
            .onKeyPress(phases: [.down, .repeat]) { press in
                ListKeys.handle(press, model: model, grid: .list) ? .handled : .ignored
            }
            .onChange(of: model.page.rowToReveal) { _, moved in
                guard let moved else { return }
                keyScroll?.cancel()
                keyScroll = Task {
                    await RowScroll.scroll(to: moved.target, model: model, proxy: proxy)
                }
            }
            .onCommand(#selector(NSResponder.selectAll(_:))) { model.page.selectAll() }
            .task { await model.page.keepScreenRead() }
            .takesFocusWhenFree($focused, cue: model.listFocusCue)
            .restoresListSpot(model: model, proxy: proxy)
            .keepsPlaceAsFilterRowChanges(model: model, proxy: proxy)
            .keepsSelectedRowAsListFolds(model: model, proxy: proxy)
            .keepsSelectedRowClearOfBar(model: model, proxy: proxy)
            // The page, no taller than the window, carries the place's name. A container round the rows alone is as tall
            // as the whole list, and VoiceOver landing on it scrolls the list to the container's middle.
            .accessibilityElement(children: .contain)
            .accessibilityLabel(WindowTitle.place(for: model))
            .environment(\.selectionIsActive, appearsActive && focused)
        }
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
        case expires
        case time
    }

    private(set) var shown: [Column]
    /// The order the list is in, or `nil` for one that no date of the item follows, which shows no date.
    let sort: SortChoice?

    let showsLabels: Bool
    /// The date column's width, which is wider where it has the label Last Activity to hold.
    let timeWidth: CGFloat
    /// Whether rows sit under the heading of their day, so the date column need say only the time.
    private let isGrouped: Bool
    private let now: Date
    /// How many days the Bin keeps an item, where its Expires column shows.
    private let retentionDays: Int?

    var isCompact: Bool { shown == [.time] }

    /// - Parameters:
    ///   - model: What the shell shows.
    ///   - rowWidth: The width of a row, or `nil` before it is known, when every column the place shows is kept.
    ///   - textSize: The interface's text size, which the columns' widths follow, so a row of larger text keeps fewer.
    init(model: ShellModel, rowWidth: CGFloat? = nil, textSize: CGFloat = TextStyle.baseSize) {
        sort = model.page.listOrder
        isGrouped = model.page.groupsByDay && sort != nil
        now = model.page.now()
        retentionDays = BinExpiry.shows(model.page.binRetentionDays) ? model.page.binRetentionDays : nil
        if model.isItemBesideList {
            shown = [.time]
        } else if model.place == .bin {
            shown = [.type, .deleted] + (retentionDays == nil ? [] : [.expires])
        } else if model.page.listsCollections {
            shown = [.count, .time]
        } else {
            let chosen: [Column] = model.page.layout.columns.map {
                switch $0 {
                case .type: .type
                case .source: .source
                case .tier: .tier
                }
            }
            shown = chosen + [.time]
        }
        if sort == nil { shown.removeAll { $0 == .time } }
        let labelsLastActivity =
            sort == .lastActivity && model.page.layout.showsColumnLabels && !model.isItemBesideList
        timeWidth = labelsLastActivity ? ColumnWidth.date : ColumnWidth.time
        if let rowWidth, !model.isItemBesideList {
            shown = Self.fitting(shown, rowWidth: rowWidth * TextStyle.baseSize / textSize, timeWidth: timeWidth)
        }
        // The Bin always names its columns, because its two dates look alike.
        showsLabels = !shown.isEmpty && shown != [.time] && (model.page.layout.showsColumnLabels || model.place == .bin)
    }

    /// How much room the name has in a row `rowWidth` wide that shows `columns`.
    static func nameRoom(_ columns: [Column], rowWidth: CGFloat, timeWidth: CGFloat = ColumnWidth.time) -> CGFloat {
        let gaps = RowSize.list.spacing * CGFloat(1 + columns.count)
        let fixed = 2 * RowSize.list.edge + PartSize.icon + gaps
        return rowWidth - fixed - columns.reduce(0) { $0 + ($1 == .time ? timeWidth : width($1)) }
    }

    /// The columns that fit a row `rowWidth` wide.
    ///
    /// While the name has less than `PartSize.nameMinimum`, Source goes first, then Type, then the tier. The time and
    /// the Bin's and collections' own columns stay.
    static func fitting(_ columns: [Column], rowWidth: CGFloat, timeWidth: CGFloat = ColumnWidth.time) -> [Column] {
        var kept = columns
        for column in [Column.source, .type, .tier]
        where nameRoom(kept, rowWidth: rowWidth, timeWidth: timeWidth) < PartSize.nameMinimum {
            kept.removeAll { $0 == column }
        }
        return kept
    }

    static func width(_ column: Column) -> CGFloat {
        switch column {
        case .type: ColumnWidth.type
        case .source: ColumnWidth.source
        case .tier: ColumnWidth.tier
        case .count: ColumnWidth.count
        case .deleted: ColumnWidth.source
        case .expires: ColumnWidth.date
        case .time: ColumnWidth.time
        }
    }

    private func width(of column: Column) -> CGFloat {
        column == .time ? timeWidth : Self.width(column)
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
            ListCell(width: width(of: column), alignment: Self.alignment(column)) {
                switch column {
                case .type: Text(verbatim: Words.columnName(.type))
                case .source: Text(verbatim: Words.columnName(.source))
                case .tier: Text(DesignWords.columnTier)
                case .count: Text(verbatim: Words.items.string)
                case .deleted: Text(DesignWords.columnDeleted)
                case .expires: Text(DesignWords.columnExpires)
                case .time:
                    if let sort { Text(verbatim: Words.dateColumn(sort)) }
                }
            }
        }
    }

    /// What VoiceOver reads of the row: its name, its type when no column shows it, then what each column shows.
    ///
    /// - Parameter deletionDate: The date the Marfa gives for deleting an item in the Bin for good, where it gave one.
    func spoken(_ row: ItemRow, names: TypeNames, deletionDate: Date? = nil) -> String {
        var parts = [RowText.name(row)]
        if !shown.contains(.type) { parts.append(names.label(row.type)) }
        for column in shown {
            switch column {
            case .type: parts.append(names.label(row.type))
            case .source: parts.append(contentsOf: RowText.source(row).map { [$0] } ?? [])
            case .tier: parts.append(contentsOf: RowText.tierLabel(row).map { [$0.name] } ?? [])
            case .count: parts.append(contentsOf: row.childCount.map { [Words.itemCount($0)] } ?? [])
            case .deleted: parts.append(ShellDates.deleted(row.updated, now: now))
            case .expires: parts.append(contentsOf: expires(row, deletionDate: deletionDate).map { [$0] } ?? [])
            case .time:
                if let sort { parts.append(time(RowText.date(of: row, sort: sort))) }
            }
        }
        return parts.joined(separator: ", ")
    }

    /// The Expires column of an item in the Bin, or `nil` while nothing in the Bin expires.
    func expires(_ row: ItemRow, deletionDate: Date?) -> String? {
        retentionDays.map {
            BinExpiry.words(deleted: row.updated, retentionDays: $0, given: deletionDate, now: now)
        }
    }

    /// The date column: only the time of day under the heading of a day, and the date under Earlier.
    private func time(_ date: Date) -> String {
        guard isGrouped, DayGroup(date, now: now) != .earlier else { return ShellDates.when(date, now: now) }
        return ShellDates.timeOfDay(date)
    }

    /// The row's columns, which take what ``spoken(_:names:deletionDate:)`` does.
    @ViewBuilder func cells(_ row: ItemRow, names: TypeNames, deletionDate: Date?) -> some View {
        ForEach(shown, id: \.self) { column in
            cell(column, of: row, names: names, deletionDate: deletionDate)
        }
    }

    /// A collection's columns in line with the items beside it: its type and its date, with the other columns left
    /// blank, since a collection's source and tier say nothing about what it holds.
    @ViewBuilder func collectionCells(_ row: ItemRow, names: TypeNames) -> some View {
        ForEach(shown, id: \.self) { column in
            switch column {
            case .type, .time: cell(column, of: row, names: names)
            default: ListCell(width: width(of: column)) { Color.clear }
            }
        }
    }

    @ViewBuilder private func cell(
        _ column: Column, of row: ItemRow, names: TypeNames, deletionDate: Date? = nil
    ) -> some View {
        ListCell(width: width(of: column), alignment: Self.alignment(column)) {
            switch column {
            case .type: Text(verbatim: names.label(row.type))
            case .source: Text(verbatim: RowText.source(row) ?? "")
            case .tier:
                if let label = RowText.tierLabel(row) {
                    TierLabel(Text(verbatim: label.name), style: label.style)
                }
            case .count:
                if let count = row.childCount { Text(count, format: .number) }
            case .deleted: Text(verbatim: ShellDates.deleted(row.updated, now: now))
            case .expires: Text(verbatim: expires(row, deletionDate: deletionDate) ?? "")
            case .time:
                if let sort { Text(verbatim: time(RowText.date(of: row, sort: sort))) }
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
            if let group = model.page.dayGroup(startingAt: index, in: listing) {
                GroupHeading(Text(verbatim: Words.dayHeading(group)), isFirst: index == 0)
            }
            if let row = listing.row(at: index) {
                ItemRowView(model: model, row: row, index: index, columns: columns)
                    .id(row.id)
            } else {
                Color.clear.scaledFrame(height: RowHeight.list)
            }
        }
    }
}

/// An item as one row: its type's icon, its name, then the columns the list shows.
struct ItemRowView: View {
    let model: ShellModel
    let row: ItemRow
    let index: Int
    let columns: RowColumns

    var body: some View {
        let selected = model.page.selection.contains(row.id)
        let names = model.marfa.catalog.typeNames
        let deletionDate = model.page.binDates.date(of: row)
        ListRow(highlight: highlight(selected: selected)) {
            ItemTypeIcon(type: row.type, names: names)
        } name: {
            if model.page.listsCollections, !columns.isCompact {
                CollectionName(row: row)
            } else {
                HStack(spacing: Spacing.step8) {
                    RowName(Text(verbatim: RowText.name(row)))
                    if !columns.shown.contains(.tier), row.state != .active, model.place != .bin {
                        TierLabel(Text(verbatim: Words.stateName(row.state)), style: .outline)
                    }
                }
            }
        } columns: {
            columns.cells(row, names: names, deletionDate: deletionDate)
        }
        .reportsPlace(ofRow: index, isSelected: selected, in: model)
        .clicks(
            select: { model.page.click(index, command: $0, shift: $1) }, released: { model.page.releaseClick(index) },
            open: openRow
        )
        .modifier(RowDrag(model: model, row: row))
        .contextMenu { RowMenu(model: model, row: row, index: index).menuItemIcons() }
        .itemElement(
            label: columns.spoken(row, names: names, deletionDate: deletionDate), isSelected: selected,
            isOpen: model.navigation.openItemID == row.id,
            select: { model.page.select(only: index) }, open: openRow)
    }

    private func openRow() {
        model.page.select(only: index)
        model.openRow(at: index)
    }

    private func highlight(selected: Bool) -> RowHighlight {
        if selected { return .selected }
        return model.navigation.openItemID == row.id ? .current : .none
    }
}

/// A collection's name on the list of every collection, then its description, which starts at the same place on every
/// row.
private struct CollectionName: View {
    let row: ItemRow

    var body: some View {
        HStack(spacing: RowSize.list.spacing) {
            HStack(spacing: Spacing.step8) {
                RowName(Text(verbatim: RowText.name(row)), isFavourite: row.tags.contains(ItemDetail.favouriteTag))
                if row.state != .active {
                    TierLabel(Text(verbatim: Words.stateName(row.state)), style: .outline)
                }
            }
            .scaledFrame(width: PartSize.nameMinimum, alignment: .leading)
            Text(verbatim: row.preview ?? "")
                .foregroundStyle(DesignColor.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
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
        if model.marfa.catalog.typeNames.isFile(row.type) {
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
            CommandItem(.restore) { act(.restore) }
            Divider()
            CommandItem(.delete) { act(.moveToBin) }
        } else {
            CommandItem(.open) { act(.openItem) }
            CommandItem(.openBesideTheList) { model.open(row.id, listed: row, as: .besideList) }
            CommandItem(.openInNewWindow) { act(.openInNewWindow) }
            if model.marfa.catalog.typeNames.isFile(row.type) {
                Button {
                    act(.quickLook)
                } label: {
                    Label(BrowserCommand.quickLook.title, systemImage: Symbol.quickLook.systemName)
                }
            }
            Divider()
            CommandItem(isFavourite ? .removeFromFavorites : .addToFavorites) {
                let (isOn, ids) = (!isFavourite, targets)
                Task { await model.setFavourite(isOn, of: ids) }
            }
            if row.tier == .feed {
                CommandItem(.moveToLibrary) { act(.keepInLibrary) }
            } else {
                CommandItem(.moveToFeed) { act(.moveToFeed) }
            }
            CommandItem(.addTag) { act(.addTag) }
            Divider()
            if let link = model.shareLink(of: row.id) {
                // The menu has no icons, so Share carries none either.
                ShareLink(item: link) { Text(Words.share.string) }
            }
            CommandItem(.copyLink) { act(.copyLink) }
            Divider()
            if row.state == .archived {
                CommandItem(.unarchive) { act(.unarchive) }
            } else {
                CommandItem(.archive) { act(.archive) }
            }
            CommandItem(.moveToBin) { act(.moveToBin) }
        }
    }

    private var isFavourite: Bool { model.marfa.isFavourite(row.id) }

    /// The items the menu acts on: the selection when the row is part of it, else the row alone.
    private var targets: [String] {
        model.page.selection.contains(row.id) ? model.targets : [row.id]
    }

    /// Runs the command on this row, or on the selection when the row is part of it.
    private func act(_ command: BrowserCommand) {
        if !model.page.selection.contains(row.id) { model.page.selection.select(only: row.id, at: index) }
        model.perform(command)
    }
}
