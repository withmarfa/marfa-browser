import SwiftUI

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
            proxy.scrollTo(target.index / columns, anchor: target.atTop ? .top : nil)
            // The rows come into view a turn later, and the place is kept from the rows that are.
            await Task.yield()
            guard !Task.isCancelled else { return }
            model.restoredListSpot()
        }
        .task(id: model.placeIsHidden) {
            guard !model.placeIsHidden, model.holdsOpenedRow else { return }
            let index = await model.openedRowToShow()
            guard !Task.isCancelled else { return }
            if let index {
                proxy.scrollTo(index / columns)
                await Task.yield()
                guard !Task.isCancelled else { return }
            }
            model.releasedOpenedRow()
        }
    }
}
