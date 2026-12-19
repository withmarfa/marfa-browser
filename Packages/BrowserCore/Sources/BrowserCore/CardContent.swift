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
    /// The file the item holds, from which this Mac can make a picture of it.
    public var file: CardFile?
    /// Where the item is, from its `latitude` and `longitude`.
    public var place: CardPlace?
    /// The rows a table or a conversation shows on its card, or `nil` for an item with none to show.
    public var rows: CardRows?
    /// A collection's first member, or `nil` for an item that is not a collection.
    public var member: CardMember?
    /// The cover an album lends the item, or `nil` for an item that borrows none: one with a picture of its own, or
    /// one that is not media.
    public var cover: CardCover?

    public init(
        text: [CardBlock]? = [], status: CardStatus? = nil, start: CardStart? = nil, duration: Double? = nil,
        mimeType: String? = nil, file: CardFile? = nil, place: CardPlace? = nil, rows: CardRows? = nil,
        member: CardMember? = nil, cover: CardCover? = nil
    ) {
        self.text = text
        self.status = status
        self.start = start
        self.duration = duration
        self.mimeType = mimeType
        self.file = file
        self.place = place
        self.rows = rows
        self.member = member
        self.cover = cover
    }
}

/// The picture an album lends an item that has none of its own, such as a song.
///
/// The picture stays on the album: a card reads the album's own thumbnail.
public enum CardCover: Hashable, Sendable {
    /// The item's albums are being read.
    case unread
    /// No album the item is in has a picture.
    case none
    /// The album that lends its picture, and when it last changed, which names the picture.
    case album(id: String, updated: Date)
}

/// The file an item holds, as a card needs it to make a picture of it.
public struct CardFile: Hashable, Sendable {
    /// The hash that names the file's bytes, which stays the same while they do.
    public var hash: String
    /// The file's size in bytes, where the item says.
    public var size: Int64?

    public init(hash: String, size: Int64?) {
        self.hash = hash
        self.size = size
    }

    /// The largest file downloaded to make its card's picture, in bytes; a larger one shows its card's icon until
    /// its bytes are on this Mac for another reason.
    public static let downloadLimit: Int64 = 25_000_000

    /// Whether the file is known to be small enough to download for its card's picture.
    public var isSmallEnoughToDownload: Bool { size.map { $0 <= Self.downloadLimit } == true }
}

/// A point on the Earth, in degrees.
public struct CardPlace: Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double

    /// A place, or `nil` where the degrees are not a point on the Earth.
    public init?(latitude: Double, longitude: Double) {
        guard latitude.isFinite, longitude.isFinite, abs(latitude) <= 90, abs(longitude) <= 180 else { return nil }
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// The rows a card shows of a table or a conversation.
public enum CardRows: Hashable, Sendable {
    /// They are being read.
    case unread
    /// A table's first rows under its columns.
    case table(CardTable)
    /// A conversation's last messages, oldest first.
    case messages([CardMessage])
}

/// The start of a table as its card shows it: its first columns and rows.
public struct CardTable: Hashable, Sendable {
    public struct Column: Hashable, Sendable {
        /// The column's label, or its name made readable.
        public var name: String
        /// Whether the column holds numbers, which line up on the right.
        public var isNumber: Bool

        public init(_ name: String, isNumber: Bool = false) {
            self.name = name
            self.isNumber = isNumber
        }
    }

    public var columns: [Column]
    /// Each row's cells, in the order of `columns`.
    public var rows: [[CardCell]]

    public init(columns: [Column], rows: [[CardCell]]) {
        self.columns = columns
        self.rows = rows
    }
}

/// One cell of a table on a card, by the kind of value it holds.
public enum CardCell: Hashable, Sendable {
    case empty
    case text(String)
    case number(Double)
    case flag(Bool)
    case date(ItemDate)
}

/// One message of a conversation on its card.
public struct CardMessage: Hashable, Sendable {
    /// Who wrote it.
    public var author: String
    /// What it says, cleaned of its Markdown, on one line.
    public var text: String

    public init(author: String, text: String) {
        self.author = author
        self.text = text
    }
}

/// A collection's first member, which its card shows on the front of its stack.
public indirect enum CardMember: Hashable, Sendable {
    /// It is being read.
    case unread
    /// The collection holds no member, or its first could not be read.
    case none
    case first(ItemRow)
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
