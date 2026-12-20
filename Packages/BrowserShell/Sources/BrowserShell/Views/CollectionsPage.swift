import AppKit
import BrowserCore
import BrowserDesign
import SwiftUI

/// What the list of every collection shows above its rows: the collections opened lately, then All Collections, each
/// a section of the page with its own heading, as Home's are.
///
/// With no recent collection, it shows nothing. The recent collections are read once the page appears, so drawing the
/// page again reads nothing.
struct RecentCollectionsHeader: View {
    let model: ShellModel
    @State private var recent: RecentCollections?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.section) {
            if let recent, case let rows = recent.rows, !rows.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.headingGap) {
                    SectionHeading(Text(DesignWords.recent))
                    RecentCollectionsStrip(model: model, rows: rows)
                }
                SectionHeading(Text(verbatim: Words.allCollections.string))
                    .padding(.bottom, Spacing.headingGap)
            }
        }
        .onAppear {
            if recent == nil {
                recent = RecentCollections(source: model.services.listings, ids: model.page.recentCollectionIDs)
            }
        }
    }
}

/// The collections opened lately, on one line of as many cards as a gallery as wide shows across.
private struct RecentCollectionsStrip: View {
    let model: ShellModel
    let rows: [ItemRow]
    @Environment(\.interfaceTextSize) private var textSize
    @State private var width: CGFloat = 0

    var body: some View {
        let count = width > 0 ? PartSize.galleryColumns(width: width, textSize: textSize) : PartSize.galleryColumns
        let column = GridItem(.flexible(), spacing: Spacing.gutter, alignment: .top)
        LazyVGrid(columns: Array(repeating: column, count: count), alignment: .leading, spacing: Spacing.gutter) {
            ForEach(rows.prefix(count)) { row in
                CollectionCard(model: model, row: row)
            }
        }
        .padding(.horizontal, Spacing.textEdge)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            width = $0
        }
    }
}

/// A collection as a card: its first member on a stack, and its name, type and time under it.
///
/// A click opens the collection's page.
private struct CollectionCard: View {
    let model: ShellModel
    let row: ItemRow

    var body: some View {
        ItemCard(model: model, row: row, time: time, placement: .grid)
            .clicks(select: nil, open: open)
            .contextMenu { CollectionMenu(model: model, row: row).menuItemIcons() }
            .modifier(OpensFromKeyboard(isOn: true, open: open))
            .itemElement(label: spoken, open: open)
    }

    private var time: String? {
        model.page.listOrder.map { ShellDates.when(RowText.date(of: row, sort: $0), now: model.page.now()) }
    }

    private func open() { model.go(to: .collection(row.id)) }

    /// What VoiceOver reads of the card: its name, its type, how many items it holds and its time.
    private var spoken: String {
        let count = row.childCount.map(Words.itemCount)
        return [RowText.name(row), model.marfa.catalog.typeNames.label(row.type), count, time]
            .compactMap(\.self).joined(separator: ", ")
    }
}

/// The menu of a collection's row or card.
private struct CollectionMenu: View {
    let model: ShellModel
    let row: ItemRow

    var body: some View {
        CommandItem(.open) { model.go(to: .collection(row.id)) }
        Divider()
        CommandItem(isFavourite ? .removeFromFavorites : .addToFavorites) {
            let (isOn, id) = (!isFavourite, row.id)
            Task { await model.setFavourite(isOn, of: id) }
        }
        Divider()
        CommandItem(.copyLink) {
            if let link = model.shareLink(of: row.id) { Pasteboard.copy(link.absoluteString) }
        }
        Divider()
        CommandItem(.moveToBin) { model.deletes.requestMoveToBin([row.id]) }
    }

    private var isFavourite: Bool { row.tags.contains(ItemDetail.favouriteTag) }
}

/// What a collection's page shows above its items: the collections nested in it under Collections, then the heading
/// Items while it holds any.
///
/// The nested collections are one listing, which the page model makes for the page and which is read a row at a time as the
/// rows show. A read that fails says so, with Try Again.
struct CollectionContents: View {
    let model: ShellModel
    @State private var rowWidth: CGFloat?

    var body: some View {
        VStack(spacing: 0) {
            if let nested, let listing = nested.listing, let error = listing.error {
                GroupHeading(Text(verbatim: Words.collections.string), isFirst: true)
                Notices {
                    Notice(
                        Text(verbatim: Words.couldNotReadNested.string), detail: Text(verbatim: Words.reason(error)),
                        actionTitle: Text(DesignWords.tryAgain), onAction: { Task { await nested.tryAgain() } })
                }
                if holdsItems { GroupHeading(Text(verbatim: Words.items.string)) }
            } else if let nested, let listing = nested.listing, listing.count > 0 {
                let columns = RowColumns(model: model, rowWidth: rowWidth)
                GroupHeading(Text(verbatim: Words.collections.string), isFirst: true)
                LazyVStack(spacing: 0) {
                    ForEach(0..<listing.count, id: \.self) { index in
                        NestedCollectionSlot(model: model, nested: nested, index: index, columns: columns)
                    }
                }
                if holdsItems { GroupHeading(Text(verbatim: Words.items.string)) }
            } else if holdsItems {
                GroupHeading(Text(verbatim: Words.items.string), isFirst: true)
            }
        }
        // The rows' own width, so the nested collections drop the same columns as the items under them.
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            rowWidth = $0 > 0 ? $0 : nil
        }
    }

    private var nested: NestedCollections? { model.page.nestedCollections }

    /// Whether the collection holds items of its own, which an empty collection's message stands for instead.
    private var holdsItems: Bool { (model.page.listing?.count ?? 0) > 0 }
}

/// One nested collection's place on its parent's page: its row once it is read.
private struct NestedCollectionSlot: View {
    let model: ShellModel
    let nested: NestedCollections
    let index: Int
    let columns: RowColumns

    var body: some View {
        Group {
            if let row = nested.listing?.row(at: index) {
                NestedCollectionRow(model: model, row: row, columns: columns)
            } else {
                Color.clear.scaledFrame(height: RowHeight.list)
            }
        }
        .onAppear { nested.rowAppeared(index) }
        .onDisappear { nested.rowDisappeared(index) }
    }
}

/// A collection nested in the one shown, as a row in line with the items under it.
///
/// A click opens its page.
private struct NestedCollectionRow: View {
    let model: ShellModel
    let row: ItemRow
    let columns: RowColumns

    var body: some View {
        ListRow {
            ItemTypeIcon(type: row.type, names: model.marfa.catalog.typeNames)
        } name: {
            RowName(
                Text(verbatim: RowText.name(row)), count: row.childCount,
                isFavourite: row.tags.contains(ItemDetail.favouriteTag))
        } columns: {
            columns.collectionCells(row, names: model.marfa.catalog.typeNames)
        }
        .clicks(select: nil) { model.go(to: .collection(row.id)) }
        .modifier(OpensFromKeyboard(isOn: true) { model.go(to: .collection(row.id)) })
        .contextMenu { CollectionMenu(model: model, row: row).menuItemIcons() }
        .itemElement(label: columns.spoken(row, names: model.marfa.catalog.typeNames)) {
            model.go(to: .collection(row.id))
        }
    }
}
