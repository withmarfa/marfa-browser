import AppKit
import BrowserCore
import BrowserDesign
import SwiftUI

/// The Collections page as a list: the collections opened lately as cards, then every top-level collection with the
/// ones nested in it under it, open by default.
///
/// `listing` holds the top-level collections and is read a row at a time as they show. Each row reads its own nested
/// collections when it shows.
struct CollectionsList<Header: View>: View {
    let model: ShellModel
    let listing: any ItemListing
    @ViewBuilder let header: Header
    @State private var tree: CollectionTree
    @State private var recent: RecentCollections

    init(model: ShellModel, listing: any ItemListing, @ViewBuilder header: () -> Header) {
        self.model = model
        self.listing = listing
        self.header = header()
        _tree = State(initialValue: CollectionTree(source: model.services.listings))
        _recent = State(
            initialValue: RecentCollections(source: model.services.listings, ids: model.recentCollectionIDs))
    }

    var body: some View {
        PageContainer {
            header
            let recentRows = recent.rows
            if !recentRows.isEmpty {
                GroupHeading(Text(DesignWords.recent), isFirst: true)
                RecentCollectionsStrip(model: model, recent: recent, rows: recentRows)
                GroupHeading(Text(verbatim: Words.allCollections))
            }
            LazyVStack(spacing: 0) {
                ForEach(0..<listing.count, id: \.self) { index in
                    CollectionSlot(model: model, listing: listing, tree: tree, index: index)
                }
            }
        }
        .accessibilityLabel(Words.collections)
    }
}

/// One top-level collection's place in the list: its row once it is read, then the collections nested in it.
private struct CollectionSlot: View {
    let model: ShellModel
    let listing: any ItemListing
    let tree: CollectionTree
    let index: Int

    var body: some View {
        VStack(spacing: 0) {
            if let row = listing.row(at: index) {
                CollectionTreeRow(model: model, tree: tree, row: row, level: 0, holdsOthers: tree.holdsOthers(row.id))
                ForEach(tree.nested(under: row.id)) { nested in
                    CollectionTreeRow(
                        model: model, tree: tree, row: nested.row, level: nested.level,
                        holdsOthers: nested.holdsOthers)
                }
            } else {
                Color.clear.frame(height: RowHeight.list)
            }
        }
        .onAppear { model.rowAppeared(index) }
        .onDisappear { model.rowDisappeared(index) }
    }
}

/// A collection as a row of the Collections page: its icon, or the chevron that shows or hides what is nested in it,
/// its name, its description, how many items it holds and when.
///
/// A click on the name opens the collection's page.
private struct CollectionTreeRow: View {
    let model: ShellModel
    let tree: CollectionTree
    let row: ItemRow
    let level: Int
    let holdsOthers: Bool

    var body: some View {
        OpeningRow(level: level, isExpanded: expansion, open: open) {
            ItemTypeIcon(type: row.type, names: model.typeNames)
        } label: {
            HStack(spacing: RowSize.list.spacing) {
                RowName(Text(verbatim: RowText.name(row)), isFavourite: row.tags.contains(ShellModel.favouriteTag))
                    .frame(width: nameWidth, alignment: .leading)
                Text(verbatim: row.preview ?? "")
                    .foregroundStyle(DesignColor.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } trailing: {
            ListCell(width: ColumnWidth.count, alignment: .trailing) {
                if let count = row.childCount { Text(count, format: .number) }
            }
            ListCell(width: ColumnWidth.time, alignment: .trailing) {
                if let order = model.listOrder {
                    Text(verbatim: ShellDates.when(RowText.date(of: row, sort: order), now: model.now()))
                }
            }
        }
        .contextMenu { CollectionMenu(model: model, row: row) }
    }

    /// The name's column, which narrows by a step for each level in, so every description starts at the same place.
    private var nameWidth: CGFloat {
        max(PartSize.nameMinimum - CGFloat(level) * Spacing.nestedStep, Spacing.nestedStep)
    }

    private var expansion: Binding<Bool>? {
        guard holdsOthers else { return nil }
        let id = row.id
        return Binding(get: { tree.isExpanded(id) }, set: { tree.setExpanded(id, $0) })
    }

    private func open() { model.go(to: .collection(row.id)) }
}

/// The collections opened lately, as cards five across.
private struct RecentCollectionsStrip: View {
    let model: ShellModel
    let recent: RecentCollections
    let rows: [ItemRow]

    private var columns: [GridItem] {
        let column = GridItem(.flexible(), spacing: Spacing.pageMargin, alignment: .top)
        return Array(repeating: column, count: PartSize.galleryColumns)
    }

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.pageMargin) {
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
        ItemCard(Text(verbatim: RowText.name(row)), fill: model.typeNames.family(row.type).fill) {
            if !shown.isEmpty { CardMosaic(shown.map(tile)).id(picturesRead) }
        } icon: {
            ItemTypeIcon(type: row.type, names: model.typeNames, size: PartSize.smallIcon)
        } meta: {
            if let count = row.childCount { Text(DesignWords.itemCount(count)) }
            if let order = model.listOrder {
                Text(verbatim: ShellDates.when(RowText.date(of: row, sort: order), now: model.now()))
            }
        }
        .contentShape(.rect)
        .onTapGesture(perform: open)
        .contextMenu { CollectionMenu(model: model, row: row) }
        .modifier(OpensFromKeyboard(isOn: true, open: open))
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
        return .fill(model.typeNames.family(member.type).fill)
    }

    /// Reads the pictures of the items shown, only while the card is on screen.
    private func readPictures(of shown: [ItemRow]) async {
        for member in shown where CardPictures.showsPicture(member) && model.cardPictures.cached(for: member) == nil {
            if await model.cardPictures.picture(for: member, from: model.backend) != nil { picturesRead += 1 }
        }
    }

    private func open() { model.go(to: .collection(row.id)) }
}

/// The menu of a collection's row or card.
private struct CollectionMenu: View {
    let model: ShellModel
    let row: ItemRow

    var body: some View {
        CommandItem(.open) { model.go(to: .collection(row.id)) }
        Divider()
        CommandItem(isFavourite ? .removeFromFavourites : .addToFavourites) {
            let change: ItemAction =
                isFavourite ? .removeTag(ShellModel.favouriteTag) : .addTag(ShellModel.favouriteTag)
            Task { await model.apply(change, to: [row.id]) }
        }
        Divider()
        CommandItem(.copyLink) {
            if let link = model.shareLink(of: row.id) { Pasteboard.copy(link.absoluteString) }
        }
        Divider()
        CommandItem(.moveToBin) { model.requestDelete([row.id]) }
    }

    private var isFavourite: Bool { row.tags.contains(ShellModel.favouriteTag) }
}

/// What a collection's page shows above its items: the collections nested in it under Collections, then the heading
/// Items.
struct CollectionContents: View {
    let model: ShellModel
    let id: String
    @State private var tree: CollectionTree
    @State private var rowWidth: CGFloat?

    init(model: ShellModel, id: String) {
        self.model = model
        self.id = id
        _tree = State(initialValue: CollectionTree(source: model.services.listings))
    }

    var body: some View {
        VStack(spacing: 0) {
            if let nested = tree.children(of: id), nested.count > 0 {
                let columns = RowColumns(model: model, rowWidth: rowWidth)
                GroupHeading(Text(verbatim: Words.collections), isFirst: true)
                ForEach(0..<nested.count, id: \.self) { index in
                    if let row = nested.row(at: index), row.id != id {
                        NestedCollectionRow(model: model, row: row, columns: columns)
                    }
                }
                GroupHeading(Text(verbatim: Words.items))
            } else {
                GroupHeading(Text(verbatim: Words.items), isFirst: true)
            }
        }
        // The rows' own width, so the nested collections drop the same columns as the items under them.
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            rowWidth = $0 > 0 ? $0 : nil
        }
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
            ItemTypeIcon(type: row.type, names: model.typeNames)
        } name: {
            RowName(
                Text(verbatim: RowText.name(row)), count: row.childCount,
                isFavourite: row.tags.contains(ShellModel.favouriteTag))
        } columns: {
            columns.collectionCells(row, names: model.typeNames)
        }
        .onTapGesture { model.go(to: .collection(row.id)) }
        .modifier(OpensFromKeyboard(isOn: true) { model.go(to: .collection(row.id)) })
        .contextMenu { CollectionMenu(model: model, row: row) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
