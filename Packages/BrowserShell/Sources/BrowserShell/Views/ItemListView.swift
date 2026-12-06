import AppKit
import BrowserCore
import Marfa
import MarfaIcons
import SwiftUI

/// A list of items, one row each, drawn only for the rows on screen.
///
/// The list holds the number of rows and an index for each. A row reads its item from the listing when it appears, so a
/// list of 50,000 draws what fits and the margin the listing reads ahead.
struct ItemListView: View {
    let model: ShellModel
    let listing: any ItemListing
    @FocusState private var focused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(0..<listing.count, id: \.self) { index in
                        RowSlot(model: model, listing: listing, index: index, compact: model.isItemBesideList)
                            .id(index)
                    }
                }
                .padding(.vertical, 4)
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

/// One row's place in the list: the row once it is read, and a blank of the same height until then.
private struct RowSlot: View {
    let model: ShellModel
    let listing: any ItemListing
    let index: Int
    let compact: Bool

    var body: some View {
        Group {
            if let row = listing.row(at: index) {
                ItemRowView(model: model, row: row, index: index, compact: compact)
            } else {
                Color.clear.frame(height: ItemRowView.height)
            }
        }
        .onAppear { model.rowAppeared(index) }
        .onDisappear { model.rowDisappeared(index) }
    }
}

/// An item as one row: its type's icon, its name, its type, its source, its tier and when it changed.
struct ItemRowView: View {
    static let height: CGFloat = 34

    let model: ShellModel
    let row: ItemRow
    let index: Int
    let compact: Bool

    var body: some View {
        let selected = model.selection.contains(row.id)
        let names = model.typeNames
        HStack(spacing: 10) {
            TypeIcon(id: model.types.first { $0.id == row.type }?.icon)
                .frame(width: 22)
                .foregroundStyle(selected ? .primary : .secondary)
            Text(verbatim: RowText.name(row))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if row.state != .active { StateTag(state: row.state) }
            if !compact {
                Text(verbatim: names.label(row.type)).frame(width: 120, alignment: .leading)
                Text(verbatim: RowText.source(row) ?? "").frame(width: 120, alignment: .leading)
                Text(verbatim: RowText.tier(row.tier) ?? "").frame(width: 64, alignment: .leading)
            }
            Text(verbatim: ShellDates.when(RowText.date(of: row, sort: model.narrowing.sort)))
                .monospacedDigit()
                .frame(width: compact ? 70 : 90, alignment: .trailing)
        }
        .font(.body)
        .foregroundStyle(.primary)
        .padding(.horizontal, 12)
        .frame(height: Self.height)
        .background(
            RoundedRectangle(cornerRadius: 6).fill(selected ? Color.accentColor.opacity(0.22) : .clear)
                .padding(.horizontal, 6)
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
        .modifier(RowDrag(model: model, row: row))
        .contextMenu { RowMenu(model: model, row: row, index: index) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A small tag on a row that is archived or in the bin.
struct StateTag: View {
    let state: ItemState

    var body: some View {
        Text(verbatim: Words.stateName(state))
            .font(.caption)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(.quaternary, in: Capsule())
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

/// The menu of a row.
struct RowMenu: View {
    let model: ShellModel
    let row: ItemRow
    let index: Int

    var body: some View {
        let inBin = row.state == .trashed
        Button(BrowserCommand.openItem.title) { act(.openItem) }
        Button(BrowserCommand.openInNewWindow.title) { act(.openInNewWindow) }
        if model.typeNames.isFile(row.type) {
            Button(BrowserCommand.quickLook.title) { act(.quickLook) }
        }
        if let link = model.shareLink(of: row.id) {
            ShareLink(item: link) { Text(Words.share) }
        }
        Button(BrowserCommand.copyLink.title) { act(.copyLink) }
        Divider()
        if inBin {
            Button(BrowserCommand.putBack.title) { act(.putBack) }
            Button(Words.deleteForGood, role: .destructive) { act(.moveToBin) }
        } else {
            Button(BrowserCommand.keepInLibrary.title) { act(.keepInLibrary) }
            Button(BrowserCommand.moveToFeed.title) { act(.moveToFeed) }
            Button(BrowserCommand.addTag.title) { act(.addTag) }
            Divider()
            Button(row.state == .archived ? BrowserCommand.unarchive.title : BrowserCommand.archive.title) {
                act(row.state == .archived ? .unarchive : .archive)
            }
            Button(BrowserCommand.moveToBin.title, role: .destructive) { act(.moveToBin) }
        }
    }

    /// Runs the command on this row, or on the selection when the row is part of it.
    private func act(_ command: BrowserCommand) {
        if !model.selection.contains(row.id) { model.selection.select(only: row.id, at: index) }
        model.perform(command)
    }
}
