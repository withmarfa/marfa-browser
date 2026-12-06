/// How an item opens from a list.
public enum ItemOpening: String, Hashable, Sendable, Codable, CaseIterable {
    /// The item fills the page, and Back returns to the list.
    case fullPane
    /// The list folds to a narrow column and the item opens beside it.
    case besideList
    /// The item opens in a window of its own.
    ///
    /// A person reaches this from an item's context menu. It is not one of the two ``choices``.
    case ownWindow

    /// The two ways a person can choose to open items from a list.
    public static let choices: [ItemOpening] = [.fullPane, .besideList]
}
