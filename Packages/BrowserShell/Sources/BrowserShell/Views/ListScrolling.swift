import SwiftUI

extension View {
    /// Puts a list back where it was left each time it appears for a place, and scrolls it to the top for a place not
    /// left before.
    ///
    /// - Parameters:
    ///   - proxy: The list's scroll view.
    ///   - columns: How many items sit in a line of the list, which is the unit its lines are scrolled by.
    func restoresListSpot(model: ShellModel, proxy: ScrollViewProxy, columns: Int) -> some View {
        task(id: model.placeMoves) {
            defer { model.restoredListSpot() }
            // The rows are laid out a turn after the list appears.
            await Task.yield()
            guard let spot = model.listSpotToRestore() else {
                proxy.scrollTo(0, anchor: .top)
                return
            }
            proxy.scrollTo(spot.index / columns, anchor: spot.atTop ? .top : nil)
        }
    }
}
