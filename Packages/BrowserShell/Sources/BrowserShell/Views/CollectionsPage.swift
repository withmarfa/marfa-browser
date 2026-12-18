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
                    RecentCollectionsStrip(model: model, recent: recent, rows: rows)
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

/// The collections opened lately, as cards five across.
private struct RecentCollectionsStrip: View {
    let model: ShellModel
    let recent: RecentCollections
    let rows: [ItemRow]

    private var columns: [GridItem] {
        let column = GridItem(.flexible(), spacing: Spacing.gutter, alignment: .top)
        return Array(repeating: column, count: PartSize.galleryColumns)
    }

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.gutter) {
            ForEach(rows) { row in
                CollectionCard(model: model, row: row, members: recent.members(of: row.id))
            }
        }
        .padding(.horizontal, Spacing.textEdge)
    }
}

/// A collection as a card: a mosaic of up to four of its items, its name, how many items it holds and when.
///
/// A collection with no items keeps the card's plain fill. A click opens the collection's page.
private struct CollectionCard: View {
    let model: ShellModel
    let row: ItemRow
    let members: (any ItemListing)?
    /// Counts the pictures read, so the mosaic draws each one as it arrives.
    @State private var picturesRead = 0

    var body: some View {
        let shown = firstMembers
        ItemCard(Text(verbatim: RowText.name(row)), fill: model.marfa.catalog.typeNames.family(row.type).fill) {
            if !shown.isEmpty { CardMosaic(shown.map(tile)).id(picturesRead) }
        } icon: {
            ItemTypeIcon(type: row.type, names: model.marfa.catalog.typeNames, size: PartSize.smallIcon)
        } meta: {
            if let count = row.childCount { Text(DesignWords.itemCount(count)) }
            if let order = model.page.listOrder {
                Text(verbatim: ShellDates.when(RowText.date(of: row, sort: order), now: model.page.now()))
            }
        }
        .clicks(select: nil, open: open)
        .contextMenu { CollectionMenu(model: model, row: row).menuItemIcons() }
        .modifier(OpensFromKeyboard(isOn: true, open: open))
        .itemElement(label: spoken, open: open)
        .task(id: shown.map(\.id)) { await readPictures(of: shown) }
    }

    /// The first items of the collection, which the mosaic shows.
    private var firstMembers: [ItemRow] {
        guard let members else { return [] }
        return (0..<min(members.count, CardMosaic.most)).compactMap(members.row(at:))
    }

    private func tile(_ member: ItemRow) -> CardMosaic.Tile {
        if let picture = model.cardPictures.cached(for: member) { return .picture(Image(nsImage: picture)) }
        if member.preview != nil { return .text }
        return .fill(model.marfa.catalog.typeNames.family(member.type).fill)
    }

    /// Reads the pictures of the items shown, only while the card is on screen.
    private func readPictures(of shown: [ItemRow]) async {
        for member in shown where CardPictures.showsPicture(member) && model.cardPictures.cached(for: member) == nil {
            if await model.cardPictures.picture(for: member, from: model.backend) != nil { picturesRead += 1 }
        }
    }

    private func open() { model.go(to: .collection(row.id)) }

    /// What VoiceOver reads of the card: its name, its type, how many items it holds and its date.
    private var spoken: String {
        var parts = [RowText.name(row), model.marfa.catalog.typeNames.label(row.type)]
        if let count = row.childCount { parts.append(Words.itemCount(count)) }
        if let order = model.page.listOrder {
            parts.append(ShellDates.when(RowText.date(of: row, sort: order), now: model.page.now()))
        }
        return parts.joined(separator: ", ")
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
