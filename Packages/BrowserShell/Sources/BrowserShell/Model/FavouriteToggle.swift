import Observation

/// The star of the open item while a change to it is being made.
///
/// The new state shows at once and is taken back if the change fails. It is kept for each item, so a page moved to
/// another item never shows the last item's star and never ignores a click of its own.
@MainActor
@Observable
final class FavouriteToggle {
    private var pending: [String: Bool] = [:]

    /// The star's state for `itemID`: the change being made to it, else what was read, else `nil` while unknown.
    func isOn(_ itemID: String, read: Bool?) -> Bool? {
        pending[itemID] ?? read
    }

    /// Adds the item to the favourites or takes it out, as the star stands now, then reads the item again.
    ///
    /// A click on an item whose last change is still being made does nothing, and nothing happens while the star is
    /// not known.
    func toggle(
        _ itemID: String, read: Bool?, set: @MainActor (Bool) async -> Bool, reload: @MainActor () async -> Void
    ) async {
        guard pending[itemID] == nil, let current = isOn(itemID, read: read) else { return }
        pending[itemID] = !current
        _ = await set(!current)
        await reload()
        pending[itemID] = nil
    }
}
