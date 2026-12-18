import Foundation
import Marfa

/// What a list row needs to know about one item.
///
/// A row holds no text and no properties beyond a short preview and what its card shows, read only for the rows on
/// screen, so a list of any size can hold the rows it draws.
public struct ItemRow: Hashable, Sendable, Identifiable {
    public var id: String
    /// The item's name, or `nil` when it has none, which the list shows as untitled.
    public var title: String?
    /// The identifier of the item's type, such as `core.note`.
    public var type: String
    /// The tier, or `nil` for an item that has none.
    public var tier: Tier?
    public var state: ItemState
    /// The name of the source that wrote the item, or `nil` when it has none.
    public var sourceName: String?
    public var created: Date
    public var updated: Date
    /// When the item or one of its rows last changed.
    ///
    /// A row change, such as a message added to a conversation, moves it and leaves ``updated`` alone.
    public var lastActivity: Date
    /// When the item happened, which is its creation time when it has no time of its own.
    public var occurred: Date
    /// Whether the item holds a small picture to show.
    public var hasThumbnail: Bool
    /// How many children the item has, or `nil` when the data layer has not counted them.
    public var childCount: Int?
    /// The item's tags, in the order the copy holds them.
    ///
    /// A tag change moves no time on the row, so a page that follows the item's tags follows these.
    public var tags: [String]
    /// The start of the item's text with its Markdown removed, as Marfa gives it for a card, or `nil` when it has none
    /// or the data layer has not read it.
    public var preview: String?
    /// What the item's card shows when it has no picture, as last read, or `nil` when the data layer has not read it.
    public var card: CardContent?

    public init(
        id: String, title: String?, type: String, tier: Tier?, state: ItemState, sourceName: String?, created: Date,
        updated: Date, occurred: Date, hasThumbnail: Bool = false, childCount: Int? = nil,
        tags: [String] = [], preview: String? = nil, card: CardContent? = nil, lastActivity: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.type = type
        self.tier = tier
        self.state = state
        self.sourceName = sourceName
        self.created = created
        self.updated = updated
        self.lastActivity = lastActivity ?? updated
        self.occurred = occurred
        self.hasThumbnail = hasThumbnail
        self.childCount = childCount
        self.tags = tags
        self.preview = preview
        self.card = card
    }
}
