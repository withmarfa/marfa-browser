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
    @State private var keyScroll: Task<Void, Never>?
    @Environment(\.appearsActive) private var appearsActive

    private var columns: [GridItem] {
        let column = GridItem(.flexible(), spacing: Spacing.gutter, alignment: .top)
        return Array(repeating: column, count: PartSize.galleryColumns)
    }

    var body: some View {
        ScrollViewReader { proxy in
            PageContainer {
                ListTop.marker
                header
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<model.page.lines(.gallery).lineCount, id: \.self) { line in
                        GalleryLine(model: model, listing: listing, line: line, columns: columns)
                            .id(line)
                    }
                }
                .scrollTargetLayout()
            }
            .onScrollTargetVisibilityChange(idType: Int.self, threshold: ListViewport.seenThreshold) { shown in
                let lines = model.page.lines(.gallery)
                model.page.rowsOnScreen(Set(shown.flatMap(lines.items(ofLine:))))
            }
            .focusable()
            .focused($focused)
            .focusedValue(\.shellListHasFocus, true)
            .focusEffectDisabled()
            .simultaneousGesture(TapGesture().onEnded { focused = true })
            .onKeyPress(phases: [.down, .repeat]) { press in
                ListKeys.handle(press, model: model, grid: .gallery) ? .handled : .ignored
            }
            .onChange(of: model.page.rowToReveal) { _, moved in
                guard let moved else { return }
                keyScroll?.cancel()
                keyScroll = Task {
                    await RowScroll.scroll(to: model.page.lines(.gallery).line(of: moved.index), proxy: proxy) {
                        model.page.viewport.visible.contains(moved.index)
                    }
                }
            }
            .onCommand(#selector(NSResponder.selectAll(_:))) { model.page.selectAll() }
            .takesFocusWhenFree($focused, cue: model.listFocusCue)
            .restoresListSpot(model: model, proxy: proxy, grid: .gallery)
            .keepsPlaceAsFilterRowChanges(model: model, proxy: proxy, grid: .gallery)
            .keepsSelectedRowAsListFolds(model: model, proxy: proxy)
            // The page, no taller than the window, carries the place's name. A container round the rows alone is as tall
            // as the whole list, and VoiceOver landing on it scrolls the list to the container's middle.
            .accessibilityElement(children: .contain)
            .accessibilityLabel(WindowTitle.text(for: model))
            .environment(\.selectionIsActive, appearsActive && focused)
        }
    }
}

/// One line of cards, under its day's heading when it starts the day, with a blank preview for a card not yet read.
///
/// A line that finds a day starting part way along it shows the cards before that day, and has the page start a line
/// there.
private struct GalleryLine: View {
    let model: ShellModel
    let listing: any ItemListing
    let line: Int
    let columns: [GridItem]

    var body: some View {
        let lines = model.page.lines(.gallery)
        let items = lines.items(ofLine: line)
        let nextDay = model.page.unfoundDayStart(in: items)
        let group = model.page.dayGroup(startingAt: items.lowerBound, in: listing)
        VStack(alignment: .leading, spacing: 0) {
            if let group {
                GroupHeading(Text(verbatim: Words.dayHeading(group)), isFirst: items.lowerBound == 0)
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.gutter) {
                ForEach(items.lowerBound..<(nextDay ?? items.upperBound), id: \.self) { index in
                    CardSlot(model: model, listing: listing, index: index)
                }
            }
            .padding(.horizontal, Spacing.textEdge)
        }
        // A day's heading keeps its own break above, so only a line that goes on with a day takes the gutter.
        .padding(.top, group == nil && line > 0 ? Spacing.gutter : 0)
        .padding(.bottom, line == lines.lineCount - 1 ? Spacing.gutter : 0)
        .task(id: nextDay) {
            if let nextDay { model.page.foundDayStart(nextDay) }
        }
    }
}

/// One card's place in the grid: the card once it is read, and its mat until then, so the grid never moves.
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
                GalleryCard(Text(verbatim: ""), type: Text(verbatim: ""), time: nil, face: .blank)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// An item as a card: what the item is on its mat, and its name, type and time under it.
///
/// A card in a list selects on a click and opens on a double click; a card on Home opens on a click.
struct ShellCard: View {
    // periphery:ignore - Equality compares each field, which tells SwiftUI when to run again.
    private struct PictureKey: Equatable {
        let id: String
        let updated: Date
        let hasThumbnail: Bool
    }

    let model: ShellModel
    let row: ItemRow
    let index: Int?
    let selectable: Bool

    @State private var picture: CardPictureRead?

    /// The card's picture as read, or before the first read what an earlier appearance of the card kept.
    private var shownPicture: CardPictureRead {
        if let picture { return picture }
        guard CardPictures.showsPicture(row) else { return .none }
        return model.cardPictures.cached(for: row).map(CardPictureRead.read) ?? .reading
    }

    var body: some View {
        let selected = selectable && model.page.selection.contains(row.id)
        let names = model.marfa.catalog.typeNames
        GalleryCard(
            Text(verbatim: RowText.name(row)), isUntitled: !RowText.hasName(title: row.title),
            type: Text(verbatim: names.label(row.type)), time: time.map { Text(verbatim: $0) }, isSelected: selected,
            face: CardFaces.face(for: row, picture: shownPicture, names: names)
        )
        .task(id: PictureKey(id: row.id, updated: row.updated, hasThumbnail: row.hasThumbnail)) { await readPicture() }
        .reportsPlace(ofRow: index ?? -1, isSelected: selected, in: model)
        .clicks(
            select: selectable ? index.map { index in { model.page.click(index, command: $0, shift: $1) } } : nil,
            released: selectable ? index.map { index in { model.page.releaseClick(index) } } : nil, open: open
        )
        .contextMenu { RowMenu(model: model, row: row, index: index ?? 0).menuItemIcons() }
        .modifier(OpensFromKeyboard(isOn: !selectable, open: open))
        .itemElement(
            label: spoken, isSelected: selected, isOpen: model.navigation.openItemID == row.id,
            select: selectAction,
            open: { [model, row, index, selectable] in Self.open(model, row, index, selectable) })
    }

    private var time: String? {
        model.page.listOrder.map { ShellDates.when(RowText.date(of: row, sort: $0)) }
    }

    private var selectAction: (@MainActor @Sendable () -> Void)? {
        guard selectable, let index else { return nil }
        return { [model] in model.page.select(only: index) }
    }

    /// What VoiceOver reads of the card: its name, its type, its time and a task's status.
    private var spoken: String {
        [RowText.name(row), model.marfa.catalog.typeNames.label(row.type), time, CardFaces.spokenStatus(of: row)]
            .compactMap(\.self).joined(separator: ", ")
    }

    /// Reads the item's own picture for its card.
    ///
    /// It reads only while the card is on screen: the task is cancelled when the card goes. A picture that cannot be
    /// read leaves the card to show what it would without one.
    private func readPicture() async {
        guard CardPictures.showsPicture(row) else {
            picture = CardPictureRead.none
            return
        }
        if let cached = model.cardPictures.cached(for: row) {
            picture = .read(cached)
            return
        }
        // A picture the item changed under stays until its new one is read.
        if case .read = picture {} else { picture = .reading }
        let read = await model.cardPictures.picture(for: row, from: model.backend)
        guard !Task.isCancelled else { return }
        picture = read.map(CardPictureRead.read) ?? CardPictureRead.none
    }

    private func open() { Self.open(model, row, index, selectable) }

    private static func open(_ model: ShellModel, _ row: ItemRow, _ index: Int?, _ selectable: Bool) {
        if selectable, let index {
            model.page.select(only: index)
            model.openRow(at: index)
        } else {
            model.open(row.id)
        }
    }
}
