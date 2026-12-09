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

    /// Scrolls to `line`, and again while `reached` is false.
    ///
    /// It returns early when its task is cancelled.
    static func scroll(
        to line: Int, anchor: UnitPoint? = nil, proxy: ScrollViewProxy, until reached: @MainActor () -> Bool
    ) async {
        proxy.scrollTo(line, anchor: anchor)
        var found = 0
        for _ in 0..<asks {
            try? await Task.sleep(for: .milliseconds(40))
            guard !Task.isCancelled else { return }
            if reached() {
                found += 1
                if found == steady { return }
            } else {
                found = 0
                proxy.scrollTo(line, anchor: anchor ?? .center)
            }
        }
    }
}

extension View {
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
        task(id: model.placeMoves) {
            guard let target = await model.listSpotToPutBack() else { return }
            let line = target.index / columns
            await RowScroll.scroll(to: line, anchor: target.atTop ? .top : nil, proxy: proxy) {
                target.atTop
                    ? model.viewport.top.map { $0 / columns } == line : model.viewport.visible.contains(target.index)
            }
            guard !Task.isCancelled else { return }
            model.restoredListSpot()
        }
        .onChange(of: model.placeIsHidden) { _, isHidden in
            if isHidden { model.holdsPlace = true }
        }
        .task(id: model.placeIsHidden) {
            guard !model.placeIsHidden, model.holdsPlace else { return }
            if let target = await model.spotToReturnTo() {
                let line = target.index / columns
                await RowScroll.scroll(to: line, anchor: target.atTop ? .top : nil, proxy: proxy) {
                    target.atTop
                        ? model.viewport.top.map { $0 / columns } == line
                        : model.viewport.visible.contains(target.index)
                }
            }
            guard !Task.isCancelled else { return }
            model.returnedToPlace()
        }
    }
}
