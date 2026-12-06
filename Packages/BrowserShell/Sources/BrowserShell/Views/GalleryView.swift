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

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                PageColumn {
                    header
                    LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.pageMargin) {
                        ForEach(0..<listing.count, id: \.self) { index in
                            CardSlot(model: model, listing: listing, index: index).id(index)
                        }
                    }
                    .padding(.horizontal, Spacing.textEdge)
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

/// One card's place in the grid: the card once it is read, and a blank preview until then.
private struct CardSlot: View {
    let model: ShellModel
    let listing: any ItemListing
    let index: Int

    var body: some View {
        Group {
            if let row = listing.row(at: index) {
                ShellCard(model: model, row: row, index: index, selectable: true)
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
    let model: ShellModel
    let row: ItemRow
    let index: Int?
    let selectable: Bool

    var body: some View {
        let selected = selectable && model.selection.contains(row.id)
        ItemCard(
            Text(verbatim: RowText.name(row)), fill: model.typeNames.family(row.type).fill, isSelected: selected
        ) {
            EmptyView()
        } icon: {
            ItemTypeIcon(type: row.type, names: model.typeNames, size: PartSize.smallIcon)
        } meta: {
            if let source = RowText.source(row) { Text(verbatim: source) }
            Text(verbatim: ShellDates.when(RowText.date(of: row, sort: model.narrowing.sort)))
        }
        .contentShape(.rect)
        .onTapGesture(count: 2) { open() }
        .onTapGesture {
            guard selectable, let index else { return open() }
            let flags = NSApp.currentEvent?.modifierFlags ?? []
            model.click(index, command: flags.contains(.command), shift: flags.contains(.shift))
        }
        .contextMenu { RowMenu(model: model, row: row, index: index ?? 0) }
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
