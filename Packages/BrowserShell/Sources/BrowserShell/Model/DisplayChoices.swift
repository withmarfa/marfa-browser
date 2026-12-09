import BrowserCore

/// What the Display menu offers where the person is, which is only what changes something there.
@MainActor
struct DisplayChoices: Equatable {
    /// Whether the page is a list that can show as a list or a gallery.
    let showsLayout: Bool
    /// Whether the order can be chosen, which the Bin fixes to when items were deleted, so its day headings hold.
    let showsOrder: Bool
    /// Whether the order menu starts with a saved view's own order, which only a saved view has.
    let showsViewOrder: Bool
    /// Whether the columns can be chosen, which they cannot where the page fixes its own or draws cards.
    let showsColumns: Bool
    let showsGrouping: Bool
    /// Whether archived items can be added, which the Bin and Home have none of.
    let showsArchived: Bool

    init(model: ShellModel) {
        let isList = model.place != .home
        showsLayout = isList
        showsOrder = isList && model.place != .bin
        showsViewOrder = showsOrder && { if case .view = model.place { true } else { false } }()
        let isCollection = { if case .collection = model.place { true } else { false } }()
        // A collection's items and the list of every collection sit under headings of their own, never under days.
        showsGrouping = isList && !isCollection && !model.page.listsCollections
        showsArchived = isList && model.place != .bin
        // The list of every collection fixes its columns to the items each holds and the date.
        showsColumns = isList && model.page.display == .list && model.place != .bin && !model.page.listsCollections
    }
}
