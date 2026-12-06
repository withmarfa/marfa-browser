import AppKit
import BrowserCore
import MarfaIcons
import SwiftUI

/// The same list as cards in a grid, drawn only for the cards on screen.
struct GalleryView: View {
    let model: ShellModel
    let listing: any ItemListing
    @FocusState private var focused: Bool

    private let columns = [GridItem(.adaptive(minimum: 160, maximum: 220), spacing: 12)]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(0..<listing.count, id: \.self) { index in
                        CardSlot(model: model, listing: listing, index: index).id(index)
                    }
                }
                .padding(14)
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

private struct CardSlot: View {
    let model: ShellModel
    let listing: any ItemListing
    let index: Int

    var body: some View {
        Group {
            if let row = listing.row(at: index) {
                ItemCard(model: model, row: row, index: index)
            } else {
                Color.clear.frame(height: ItemCard.height)
            }
        }
        .onAppear { model.rowAppeared(index) }
        .onDisappear { model.rowDisappeared(index) }
    }
}

/// An item as a card: its type's icon, its name, and its type and when it changed.
private struct ItemCard: View {
    static let height: CGFloat = 124

    let model: ShellModel
    let row: ItemRow
    let index: Int

    var body: some View {
        let selected = model.selection.contains(row.id)
        VStack(alignment: .leading, spacing: 6) {
            TypeIcon(id: model.types.first { $0.id == row.type }?.icon)
                .font(.title)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 44)
            Text(verbatim: RowText.name(row)).lineLimit(2).font(.body)
            Text(
                verbatim:
                    "\(model.typeNames.label(row.type)), \(ShellDates.when(RowText.date(of: row, sort: model.narrowing.sort)))"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 10).fill(
                selected ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.08))
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            model.click(index, command: false, shift: false)
            model.openRow(at: index)
        }
        .onTapGesture {
            let flags = NSApp.currentEvent?.modifierFlags ?? []
            model.click(index, command: flags.contains(.command), shift: flags.contains(.shift))
        }
        .contextMenu { RowMenu(model: model, row: row, index: index) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
