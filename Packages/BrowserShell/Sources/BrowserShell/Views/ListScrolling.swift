import SwiftUI

/// Scrolls a list to a row until the row is where it was asked to be.
///
/// A lazy list guesses the height of the rows it has not drawn, so one jump to a row far away can land a few rows short.
/// The rows drawn on the way correct the guess, and a row only just in the scroll view's frame can lie under what covers
/// its foot, so the jump is made again, to the middle when it had no place to go to, until the scroll view reports the
/// row. A list that sits at the row's offset but has stopped reporting its rows ignores a jump to where it already is, so
/// every fourth miss jumps away first, and the next jump back makes it draw the rows again.
@MainActor
enum RowScroll {
    /// How many times the scroll view is asked, and how many asks in a row find the row reported, which show the rows
    /// drawn on the way have stopped moving it.
    private static let asks = 40
    private static let steady = 3

    /// Scrolls to `line`, and again while `reached` is false.
    ///
    /// It returns early when its task is cancelled.
    static func scroll(
        to line: Int, anchor: UnitPoint? = nil, proxy: ScrollViewProxy, until reached: @MainActor () -> Bool
    ) async {
        proxy.scrollTo(line, anchor: anchor)
        var found = 0
        var missed = 0
        for _ in 0..<asks {
            try? await Task.sleep(for: .milliseconds(40))
            guard !Task.isCancelled else { return }
            if reached() {
                found += 1
                if found == steady { return }
            } else {
                found = 0
                missed += 1
                if missed.isMultiple(of: 4) {
                    proxy.scrollTo(max(line - 40, 0), anchor: .top)
                } else {
                    proxy.scrollTo(line, anchor: anchor ?? .center)
                }
            }
        }
    }
}

extension RowScroll {
    /// Scrolls the list so the row the selection ends at shows above the selection bar, when part of it shows under the
    /// bar or at the edge, and leaves a list alone whose selected row is out of sight or already clear.
    ///
    /// The row is drawn only when the list has laid it out, so it waits a moment for the row to say where it sits.
    static func clearSelected(model: ShellModel, proxy: ScrollViewProxy, columns: Int) async {
        guard model.page.selectedRowIsNearView(columns: columns) else { return }
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(40))
            guard !Task.isCancelled else { return }
            guard let selected = model.page.selectedRowPlace else { continue }
            guard selected.isShown, !selected.isClear else { return }
            await scroll(to: selected.index / columns, anchor: .center, proxy: proxy) {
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
        onGeometryChange(for: ListViewport.RowPlace?.self) { proxy in
            guard isSelected, let bounds = proxy.bounds(of: .scrollView) else { return nil }
            // The bounds come in the row's own space, so they move by where the row sits to be in the scroll view's.
            let frame = proxy.frame(in: .scrollView)
            return ListViewport.RowPlace(frame: frame, area: bounds.offsetBy(dx: frame.minX, dy: frame.minY))
        } action: {
            model.page.rowPlaced(index, at: $0)
        }
        .onDisappear { model.page.rowPlaced(index, at: nil) }
    }

    /// Puts a list back where it was left each time it appears for a place, and scrolls it to the top for a place not
    /// left before.
    ///
    /// When the list is shown again after an item filled the page, it brings the row the item was opened from into view
    /// if that row is not in view.
    ///
    /// - Parameters:
    ///   - proxy: The list's scroll view.
    ///   - columns: How many items sit in a line of the list, which is the unit its lines are scrolled by.
    func restoresListSpot(model: ShellModel, proxy: ScrollViewProxy, columns: Int) -> some View {
        task(id: model.page.placeMoves) {
            guard let target = await model.page.listSpotToPutBack() else { return }
            let line = target.index / columns
            await RowScroll.scroll(to: line, anchor: target.atTop ? .top : nil, proxy: proxy) {
                target.atTop
                    ? model.page.viewport.top.map { $0 / columns } == line
                    : model.page.viewport.visible.contains(target.index)
            }
            guard !Task.isCancelled else { return }
            await RowScroll.clearSelected(model: model, proxy: proxy, columns: columns)
            guard !Task.isCancelled else { return }
            model.page.restoredListSpot()
        }
        .onChange(of: model.placeIsHidden) { _, isHidden in
            if isHidden { model.page.holdsPlace = true }
        }
        .task(id: model.placeIsHidden) {
            guard !model.placeIsHidden, model.page.holdsPlace else { return }
            if let target = await model.page.spotToReturnTo() {
                let line = target.index / columns
                await RowScroll.scroll(to: line, anchor: target.atTop ? .top : nil, proxy: proxy) {
                    target.atTop
                        ? model.page.viewport.top.map { $0 / columns } == line
                        : model.page.viewport.visible.contains(target.index)
                }
            }
            guard !Task.isCancelled else { return }
            await RowScroll.clearSelected(model: model, proxy: proxy, columns: columns)
            guard !Task.isCancelled else { return }
            model.page.returnedToPlace()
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
    /// - Parameters:
    ///   - proxy: The list's scroll view.
    ///   - columns: How many items sit in a line of the list, which is the unit its lines are scrolled by.
    func keepsPlaceAsFilterRowChanges(model: ShellModel, proxy: ScrollViewProxy, columns: Int) -> some View {
        modifier(KeepsPlaceAsFilterRowChanges(model: model, proxy: proxy, columns: columns))
    }
}

private struct KeepsPlaceAsFilterRowChanges: ViewModifier {
    let model: ShellModel
    let proxy: ScrollViewProxy
    let columns: Int
    @State private var putting: Task<Void, Never>?

    func body(content: Content) -> some View {
        content.onChange(of: ListHeader.showsFilters(model: model, filtersShown: model.page.filtersShown)) {
            guard let top = model.page.viewport.top, top > 0 else { return }
            let line = top / columns
            putting?.cancel()
            putting = Task {
                await Task.yield()
                await RowScroll.scroll(to: line, anchor: .top, proxy: proxy) {
                    model.page.viewport.top.map { $0 / columns } == line
                }
            }
        }
    }
}
