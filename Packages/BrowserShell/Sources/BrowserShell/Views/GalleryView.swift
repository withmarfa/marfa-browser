import AppKit
import BrowserCore
import BrowserDesign
import SwiftUI

/// The same list as cards in a grid, drawn only for the cards on screen.
struct GalleryView<Header: View>: View {
    let model: ShellModel
    let listing: any ItemListing
    @ViewBuilder let header: Header
    @FocusState private var focused: Bool

    private var columns: [GridItem] {
        let column = GridItem(.flexible(), spacing: Spacing.pageMargin, alignment: .top)
        return Array(repeating: column, count: PartSize.galleryColumns)
    }

    private var lineCount: Int { (listing.count + PartSize.galleryColumns - 1) / PartSize.galleryColumns }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                PageColumn {
                    header
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(0..<lineCount, id: \.self) { line in
                            GalleryLine(model: model, listing: listing, line: line, columns: columns)
                                .id(line)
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
                if let moved { proxy.scrollTo(moved / PartSize.galleryColumns) }
                return .handled
            }
            .onCommand(#selector(NSResponder.selectAll(_:))) { model.selectAll() }
            .takesFocusWhenFree($focused)
            .accessibilityLabel(Words.itemList)
        }
    }
}

/// One line of cards, each stretch of one day under its heading, with a blank preview for a card not yet read.
private struct GalleryLine: View {
    let model: ShellModel
    let listing: any ItemListing
    let line: Int
    let columns: [GridItem]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let runs = model.galleryRuns(line: line, columns: columns.count, in: listing)
            ForEach(runs, id: \.indices.lowerBound) { run in
                if let group = run.heading {
                    GroupHeading(Text(verbatim: Words.dayHeading(group)), isFirst: run.isFirst)
                }
                LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.pageMargin) {
                    ForEach(run.indices, id: \.self) { index in
                        CardSlot(model: model, listing: listing, index: index)
                    }
                }
                .padding(.horizontal, Spacing.textEdge)
                .padding(.bottom, run.endsGroup ? Spacing.step8 : Spacing.pageMargin)
            }
        }
    }
}

/// One card's place in the grid: the card once it is read, and a blank preview until then.
private struct CardSlot: View {
    let model: ShellModel
    let listing: any ItemListing
    let index: Int

    var body: some View {
        Group {
            if let row = listing.row(at: index) {
                ShellCard(model: model, row: row, index: index, selectable: true)
                    .id(row.id)
            } else {
                Color.clear.aspectRatio(PartSize.cardRatio, contentMode: .fit)
            }
        }
        .onAppear { model.rowAppeared(index) }
        .onDisappear { model.rowDisappeared(index) }
    }
}

/// An item as a card: its type's badge, its name, and where it came from and when.
///
/// A card in a list selects on a click and opens on a double click; a card on Home opens on a click.
struct ShellCard: View {
    private struct PictureKey: Equatable {
        let id: String
        let updated: Date
    }

    let model: ShellModel
    let row: ItemRow
    let index: Int?
    let selectable: Bool

    @State private var picture: NSImage?
    @State private var excerpt: String?

    /// What the card shows of its item once read, or what an earlier appearance of the card kept.
    private var shownPicture: NSImage? { picture ?? model.cardPictures.cached(for: row) }
    private var shownExcerpt: String? {
        shownPicture == nil ? excerpt ?? model.cardExcerpts.cached(for: row) : nil
    }

    var body: some View {
        let selected = selectable && model.selection.contains(row.id)
        ItemCard(
            Text(verbatim: RowText.name(row)), excerpt: shownExcerpt.map { Text(verbatim: $0) },
            fill: model.typeNames.family(row.type).fill, isSelected: selected
        ) {
            if let shownPicture {
                Image(nsImage: shownPicture).resizable().scaledToFill()
            }
        } icon: {
            ItemTypeIcon(type: row.type, names: model.typeNames, size: PartSize.smallIcon)
        } meta: {
            if let source = RowText.source(row) { Text(verbatim: source) }
            Text(verbatim: ShellDates.when(RowText.date(of: row, sort: model.narrowing.sort)))
        }
        .task(id: PictureKey(id: row.id, updated: row.updated)) { await readFace() }
        .contentShape(.rect)
        .onTapGesture(count: 2) { open() }
        .onTapGesture {
            guard selectable, let index else { return open() }
            let flags = NSApp.currentEvent?.modifierFlags ?? []
            model.click(index, command: flags.contains(.command), shift: flags.contains(.shift))
        }
        .contextMenu { RowMenu(model: model, row: row, index: index ?? 0) }
    }

    /// Shows the item's own picture on its card when it has one, or else the first words of its text.
    ///
    /// Both are read only while the card is on screen: the task is cancelled when the card goes.
    private func readFace() async {
        picture = nil
        excerpt = nil
        if CardPictures.showsPicture(row) {
            picture = model.cardPictures.cached(for: row)
            if picture == nil { picture = await model.cardPictures.picture(for: row, from: model.backend) }
            if picture != nil { return }
        }
        excerpt = model.cardExcerpts.cached(for: row)
        if excerpt == nil { excerpt = await model.cardExcerpts.excerpt(for: row, from: model.backend) }
    }

    private func open() {
        if selectable, let index {
            model.click(index, command: false, shift: false)
            model.openRow(at: index)
        } else {
            model.open(row.id)
        }
    }
}
