import Foundation
import Marfa

/// What a gallery card can show of an item beyond its picture, read from the item the list already holds.
public struct CardContent: Hashable, Sendable {
    /// The start of the item's text, cleaned of its Markdown, as the blocks a card's sheet draws, or `nil` while it is
    /// being cleaned.
    public var text: [CardBlock]?
    /// Where the item stands, for a type with a status field.
    public var status: CardStatus?
    /// When the item starts, where it holds a `starts_at` known to the day.
    public var start: CardStart?
    /// How long the item plays, in seconds.
    public var duration: Double?
    /// The type of the file the item holds, such as `application/zip`.
    public var mimeType: String?

    public init(
        text: [CardBlock]? = [], status: CardStatus? = nil, start: CardStart? = nil, duration: Double? = nil,
        mimeType: String? = nil
    ) {
        self.text = text
        self.status = status
        self.start = start
        self.duration = duration
        self.mimeType = mimeType
    }
}

/// One block of an item's text on a card: a heading, a paragraph or an item of a list.
public struct CardBlock: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case heading
        case paragraph
        case listItem
    }

    public var kind: Kind
    /// The block's words, with a line break where the text has one.
    public var text: String

    public init(_ kind: Kind, _ text: String) {
        self.kind = kind
        self.text = text
    }
}

/// An item's status as a card shows it: the word the item holds, its group, and the date that goes with it.
public struct CardStatus: Hashable, Sendable {
    /// The word the item holds in its type's status field, such as `in_progress` or `blocked`.
    public var word: String
    public var group: StatusGroup
    /// When the item is due, from `due_at`.
    public var due: CardDue?
    /// When the item was completed, from `completed_at`.
    public var completed: ItemDate?

    public init(word: String, group: StatusGroup, due: CardDue? = nil, completed: ItemDate? = nil) {
        self.word = word
        self.group = group
        self.due = due
        self.completed = completed
    }
}

/// When an item starts, known at least to the day.
public struct CardStart: Hashable, Sendable {
    /// The moment it starts; for a whole day, the start of that day on this Mac.
    public var date: Date
    /// Whether the start names a time of day as well as the day.
    public var hasTime: Bool

    public init(date: Date, hasTime: Bool) {
        self.date = date
        self.hasTime = hasTime
    }
}

/// When a task is due, as precisely as the task knows it.
public struct CardDue: Hashable, Sendable {
    /// How much of the date is known: the year, the month, the day or the time.
    public enum Precision: Hashable, Sendable {
        case year
        case month
        case day
        case time
    }

    /// The moment it is due, for ``Precision/time``; otherwise the start, on this Mac, of the year, month or day.
    public var date: Date
    public var precision: Precision

    public init(date: Date, precision: Precision) {
        self.date = date
        self.precision = precision
    }
}
