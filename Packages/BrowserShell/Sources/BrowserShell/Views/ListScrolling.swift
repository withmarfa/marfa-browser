import AppKit
import SwiftUI

/// Scrolls a list to a row until the row is where it was asked to be.
///
/// A lazy list guesses the height of the rows it has not drawn, so one jump to a row far away can land a few rows short.
/// The rows drawn on the way correct the guess, and a row only just in the scroll view's frame can lie under what covers
/// its foot, so the jump is made again, to the middle when it had no place to go to, until the scroll view reports the
/// row.
@MainActor
enum RowScroll {
    /// How many times the scroll view is asked, and how many asks in a row find the row reported, which show the rows
    /// drawn on the way have stopped moving it.
    private static let asks = 40
    private static let steady = 3

    /// Scrolls to the view identified as `line`, and again while `reached` is false.
    ///
    /// A list shown again can sit at the row's offset while it still reports the rows it drew somewhere else, and it
    /// ignores a jump to where it already is. While `isStuck`, every fourth ask jumps to the top, so the next jump back
    /// makes it draw its rows. It returns early when its task is cancelled.
    static func scroll(
        to line: some Hashable, anchor: UnitPoint? = nil, proxy: ScrollViewProxy,
        isStuck: @MainActor () -> Bool = { false }, until reached: @MainActor () -> Bool
    ) async {
        proxy.scrollTo(line, anchor: anchor)
        var found = 0
        for ask in 1...asks {
            try? await Task.sleep(for: .milliseconds(40))
            guard !Task.isCancelled else { return }
            if reached() {
                found += 1
                if found == steady { return }
            } else {
                found = 0
                // Never on the last ask, which would leave the list at the top.
                if ask.isMultiple(of: 4), ask < asks, isStuck() {
                    proxy.scrollTo(0, anchor: .top)
                } else {
                    proxy.scrollTo(line, anchor: anchor ?? .center)
                }
            }
        }
    }
}

extension RowScroll {
    /// Scrolls the list just far enough that the row the selection ends at shows above the selection bar, when part of
    /// it shows under the bar or at the edge, and leaves a list alone whose selected row is out of sight or already clear.
    ///
    /// A row cut at the top comes down to the top, and any other up to the bar, which the list's foot keeps as its
    /// margin. The row is drawn only when the list has laid it out, so it waits a moment for the row to say where it
    /// sits.
    static func clearSelected(model: ShellModel, proxy: ScrollViewProxy) async {
        guard model.page.selectedRowIsNearView(grid: model.page.grid) else { return }
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(40))
            guard !Task.isCancelled else { return }
            guard let selected = model.page.selectedRowPlace else { continue }
            guard selected.isShown, !selected.isClear else { return }
            let anchor: UnitPoint = selected.place.frame.minY < selected.place.area.minY ? .top : .bottom
            await scroll(to: model.page.lines(model.page.grid).line(of: selected.index), anchor: anchor, proxy: proxy) {
                model.page.selectedRowPlace?.isClear == true
            }
            return
        }
    }
}

extension View {
    /// Has a selected row, or the open one, say where it sits in the scroll view, so a list can keep it above the
    /// selection bar.
    func reportsPlace(ofRow index: Int, isSelected: Bool, in model: ShellModel) -> some View {
        modifier(ReportsRowPlace(index: index, isSelected: isSelected, model: model))
    }

    /// Puts a list back where it was left each time it appears for a place, and scrolls it to the top for a place not
    /// left before.
    ///
    /// When the list is shown again after an item filled the page, it brings the row the item was opened from into view
    /// if that row is not in view.
    ///
    /// - Parameter proxy: The list's scroll view.
    func restoresListSpot(model: ShellModel, proxy: ScrollViewProxy) -> some View {
        task(id: model.page.placeMoves) {
            guard let target = await model.page.listSpotToPutBack() else { return }
            await RowScroll.scroll(to: target, model: model, proxy: proxy)
            guard !Task.isCancelled else { return }
            await RowScroll.clearSelected(model: model, proxy: proxy)
            guard !Task.isCancelled else { return }
            model.page.restoredListSpot()
        }
        .onChange(of: model.placeIsHidden) { _, isHidden in
            if isHidden { model.page.holdsPlace = true }
        }
        // Keyed on the place while it shows, so moving to another place stops a return to the last one.
        .task(id: model.placeIsHidden ? nil : model.page.placeMoves) {
            guard !model.placeIsHidden, model.page.holdsPlace else { return }
            if let target = await model.page.spotToReturnTo() {
                await RowScroll.scroll(
                    to: target, model: model, proxy: proxy,
                    isStuck: { model.page.viewport.isFar(from: target.index) })
            }
            guard !Task.isCancelled else { return }
            await RowScroll.clearSelected(model: model, proxy: proxy)
            guard !Task.isCancelled else { return }
            model.page.returnedToPlace()
        }
    }

    /// Scrolls the row the selection ends at clear of the selection bar as the bar comes up over it, as when the last
    /// row in view is selected.
    ///
    /// It leaves a list being put back to `restoresListSpot`, which clears the row itself. After a click it waits out a
    /// double-click first, so the second click of one lands on the row the first one selected.
    func keepsSelectedRowClearOfBar(model: ShellModel, proxy: ScrollViewProxy) -> some View {
        task(id: model.page.selectionBarCover) {
            guard model.page.selectionBarCover > 0 else { return }
            if model.page.selectedByMouse { try? await Task.sleep(for: .seconds(NSEvent.doubleClickInterval)) }
            guard !Task.isCancelled, !model.placeIsHidden, !model.page.isRestoringListSpot else { return }
            await RowScroll.clearSelected(model: model, proxy: proxy)
        }
    }

    /// Keeps the selected row where it was on screen as the list folds beside an item or opens out again, which
    /// changes the height of what sits above the rows, and as the gallery's columns change, which moves the row into
    /// another line.
    ///
    /// A list at its top stays at its top, header and all.
    func keepsSelectedRowAsListFolds(model: ShellModel, proxy: ScrollViewProxy) -> some View {
        modifier(KeepsSelectedRowAsListFolds(model: model, proxy: proxy))
    }
}

/// Has a row say where it sits while it is drawn.
///
/// A row on its way out of a lazy list can still report its geometry after it has disappeared, as laid out before the
/// change that removed it, as when the gallery's columns change; a place reported then would stay for a row no longer
/// drawn.
private struct ReportsRowPlace: ViewModifier {
    let index: Int
    let isSelected: Bool
    let model: ShellModel
    @State private var report = Report()

    @MainActor private final class Report {
        var isDrawn = false
        var place: ListViewport.RowPlace?
    }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: ListViewport.RowPlace?.self) { proxy in
                guard isSelected, let bounds = proxy.bounds(of: .scrollView) else { return nil }
                // The bounds come in the row's own space, so they move by where the row sits to be in the scroll view's.
                let frame = proxy.frame(in: .scrollView)
                return ListViewport.RowPlace(frame: frame, area: bounds.offsetBy(dx: frame.minX, dy: frame.minY))
            } action: { place in
                report.place = place
                if report.isDrawn { model.page.rowPlaced(index, at: place) }
            }
            .onAppear {
                report.isDrawn = true
                if let place = report.place { model.page.rowPlaced(index, at: place) }
            }
            .onDisappear {
                report.isDrawn = false
                model.page.rowGone(index, from: report.place)
            }
    }
}

/// The top of a list's page, above its header, which a list scrolls to when it goes to its top.
enum ListTop: Hashable {
    case id

    /// Marks the top of the page, before its header.
    static var marker: some View { Color.clear.frame(height: 0).id(ListTop.id) }
}

extension RowScroll {
    /// Scrolls the list to `target`, going to the very top, above the header, for its first line at the top.
    ///
    /// It reads the list's lines as it goes, since the gallery's columns can change while it scrolls.
    static func scroll(
        to target: ListScrollTarget, model: ShellModel, proxy: ScrollViewProxy,
        isStuck: @MainActor () -> Bool = { false }
    ) async {
        let line = model.page.lines(model.page.grid).line(of: target.index)
        guard !(target.atTop && line == 0) else {
            await scroll(to: ListTop.id, anchor: .top, proxy: proxy) { model.page.viewport.top == 0 }
            return
        }
        await scroll(to: line, anchor: target.atTop ? .top : nil, proxy: proxy, isStuck: isStuck) {
            target.atTop
                ? model.page.viewport.top.map(model.page.lines(model.page.grid).line(of:)) == line
                : model.page.viewport.visible.contains(target.index)
        }
    }
}

extension RowScroll {
    /// Scrolls the line that holds the row at `index` to the top, once the list has been laid out again: after a change
    /// above the rows, or to the gallery's columns, which moves every row into another line.
    static func scrollToTop(ofLineWith index: Int, model: ShellModel, proxy: ScrollViewProxy) async {
        await Task.yield()
        let line = model.page.lines(model.page.grid).line(of: index)
        await scroll(to: line, anchor: .top, proxy: proxy) {
            model.page.viewport.top.map(model.page.lines(model.page.grid).line(of:)) == line
        }
    }
}

private struct KeepsSelectedRowAsListFolds: ViewModifier {
    let model: ShellModel
    let proxy: ScrollViewProxy
    @State private var isAtTop = true
    @State private var keeping: Task<Void, Never>?
    /// The selected row and how far below the top of the scroll view it sat as the list last folded or opened out.
    ///
    /// The gallery's columns change a layout after the fold, with the row laid out in the old columns at the new width
    /// in between, so a change of columns keeps the row from here until the list is scrolled or the selection changes.
    @State private var held: Held?

    private struct Held {
        var id: String
        var index: Int
        var offset: CGFloat
    }

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) {
                $0.contentOffset.y + $0.contentInsets.top <= 1
            } action: {
                isAtTop = $1
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { release() }
            }
            .onChange(of: model.page.selection) { release() }
            .onChange(of: model.page.placeMoves) { release() }
            .onChange(of: model.isItemBesideList) {
                held = nil
                hold()
            }
            .onChange(of: model.page.galleryColumns) { columnsChanged() }
    }

    /// Keeps the selected row where it sits now, when it shows.
    @discardableResult
    private func hold() -> Bool {
        // A list at its top stays there by itself; the rows only move down by what the header gains.
        guard !isAtTop, !model.placeIsHidden, let place = model.page.selectedRowPlace, place.isShown,
            let id = model.page.id(at: place.index)
        else { return false }
        held = Held(id: id, index: place.index, offset: place.place.frame.minY - place.place.area.minY)
        keep()
        return true
    }

    /// The rows move into other lines, so the selected row held or on screen is kept where it was, and with none the
    /// list goes back to the line its first row on screen is in now.
    private func columnsChanged() {
        guard !isAtTop, !model.placeIsHidden else { return }
        if held != nil {
            keep()
        } else if !hold(), let top = model.page.viewport.top, top > 0 {
            keeping?.cancel()
            keeping = Task { await RowScroll.scrollToTop(ofLineWith: top, model: model, proxy: proxy) }
        }
    }

    /// Lets the row go, for a scroll, a selection or a place of the person's own.
    private func release() {
        held = nil
        keeping?.cancel()
    }

    private func keep() {
        guard let held else { return }
        keeping?.cancel()
        keeping = Task { await keep(held) }
    }

    /// Scrolls the held row back to its offset below the top of the scroll view once the list has been laid out again,
    /// or as near as the row's height lets it stay whole above the selection bar.
    ///
    /// The lazy list measures rows above as they are drawn, which can push the row out of sight after it was put back,
    /// so it goes to the row's line again then, a few times at most.
    private func keep(_ held: Held) async {
        func shift() -> CGFloat? {
            guard let now = model.page.selectedRowPlace, model.page.id(at: now.index) == held.id else { return nil }
            let room = now.place.area.height - now.place.frame.height
            return now.place.frame.minY - now.place.area.minY - min(max(held.offset, 0), max(room, 0))
        }
        try? await Task.sleep(for: .milliseconds(40))
        for _ in 1...3 {
            guard !Task.isCancelled else { return }
            if shift() == nil {
                // The row is not drawn, as when the gallery's columns change and it moves into a line far off.
                let line = model.page.lines(model.page.grid).line(of: held.index)
                await RowScroll.scroll(to: line, anchor: .top, proxy: proxy) { shift() != nil }
            }
            guard let now = model.page.selectedRowPlace, let moved = shift() else { continue }
            guard abs(moved) > 1 else { return }
            let room = now.place.area.height - now.place.frame.height
            let anchor = UnitPoint(x: 0.5, y: room > 0 ? min(max(held.offset / room, 0), 1) : 0)
            await RowScroll.scroll(to: held.id, anchor: anchor, proxy: proxy) { shift().map { abs($0) <= 1 } ?? true }
        }
    }
}

extension View {
    /// Puts a list back at the row it showed first when its header gains or loses the filter row while it is scrolled
    /// down.
    ///
    /// The row moves everything under it, and with a jump to the header's button in the same update the lazy list keeps
    /// drawing rows for the offset it had and none for the one it has, until the next scroll.
    ///
    /// - Parameter proxy: The list's scroll view.
    func keepsPlaceAsFilterRowChanges(model: ShellModel, proxy: ScrollViewProxy) -> some View {
        modifier(KeepsPlaceAsFilterRowChanges(model: model, proxy: proxy))
    }
}

private struct KeepsPlaceAsFilterRowChanges: ViewModifier {
    let model: ShellModel
    let proxy: ScrollViewProxy
    @State private var putting: Task<Void, Never>?

    func body(content: Content) -> some View {
        content.onChange(of: ListHeader.showsFilters(model: model, filtersShown: model.page.filtersShown)) {
            guard let top = model.page.viewport.top, top > 0 else { return }
            putting?.cancel()
            putting = Task { await RowScroll.scrollToTop(ofLineWith: top, model: model, proxy: proxy) }
        }
    }
}
