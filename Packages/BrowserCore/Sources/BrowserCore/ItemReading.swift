import Foundation
import Marfa

/// An item that another item links to, as a row in the panel names it.
public struct RelatedItem: Hashable, Sendable, Identifiable {
    public var id: String
    /// The item's name, or `nil` when it has none.
    public var title: String?
    /// The identifier of the item's type, such as `core.note`.
    public var type: String

    public init(id: String, title: String?, type: String) {
        self.id = id
        self.title = title
        self.type = type
    }
}

/// How an item links to the items in a group, seen from the item whose panel shows them.
public enum LinkKind: Hashable, Sendable, CaseIterable {
    /// This is the item's parent (`parent-of`, incoming).
    case parent
    /// These are the item's children, such as a task's subtasks (`parent-of`, outgoing).
    case children
    /// The item is a member of these (`in-collection`, outgoing).
    case inCollection
    /// These are the members of the item, a container (`in-collection`, incoming).
    case contents
    /// The item's file sits in these folders (`in-folder`, outgoing).
    case inFolder
    /// The item is a message in this thread (`in-thread`, outgoing).
    case inThread
    /// The item is an attachment of these (`attached-to`, outgoing).
    case attachedTo
    /// These are attachments of the item (`attached-to`, incoming).
    case attachments
    /// The item mentions these, in its text or by an edge (`references`, outgoing).
    case references
    /// These mention the item (`references`, incoming).
    case referencedBy
    /// The item is about these (`about`, outgoing).
    case about
    /// These are about the item (`about`, incoming).
    case subjectOf
    /// These are excerpts taken from the item (`excerpt-of`, incoming).
    case excerpts
}

/// The items one kind of link reaches, as many as the panel shows.
public struct LinkGroup: Hashable, Sendable, Identifiable {
    public var kind: LinkKind
    /// The first items, in the order the copy holds the links.
    public var items: [RelatedItem]
    /// How many more items than `items` holds are known to be there.
    public var more: Int
    /// Whether `more` is every item left.
    ///
    /// It is not when the read stopped before the end of a long list of links, so
    /// more may follow that the group does not count.
    public var moreIsCounted: Bool
    public var id: LinkKind { kind }

    public init(kind: LinkKind, items: [RelatedItem], more: Int = 0, moreIsCounted: Bool = true) {
        self.kind = kind
        self.items = items
        self.more = more
        self.moreIsCounted = moreIsCounted
    }
}

/// Where the original of a conflicted copy stands, as this Mac's copy holds it.
public enum ConflictedCopyOriginal: Hashable, Sendable {
    /// The original is here and not in the Bin, so the page can open it.
    case here(RelatedItem)
    /// The original is in the Bin.
    case inBin
    /// The copy holds no such item, or the link to it has not reached this Mac.
    case notOnThisMac
}

/// What the panel and the page read about one item beyond its row: its tags, the properties the page asked for, what it
/// links to and is linked from, and the headings of its text.
public struct ItemDetail: Hashable, Sendable {
    /// The tag that marks an item as a favourite.
    public static let favouriteTag = "favorite"
    /// What to ask for in place of property names to read every property the item holds, which no field is named.
    public static let everyProperty = "*"

    /// Every tag on the item, the favourite tag included.
    public var tags: [String]
    /// The properties the read asked for that the item holds, and no others.
    public var properties: JSONObject
    public var links: [LinkGroup]
    /// Whether the links could not be read, as while the copy downloads everything again: `links` and
    /// `conflictedCopyOf` then say nothing, and a read after ``ItemCounting/edgeChanges()`` says something may.
    public var linksAreUnread: Bool
    /// The headings of the item's text, in order.
    public var headings: [MarkdownHeading]
    /// The version of the item these were read at, which a change to one of its properties is written at.
    public var version: Int64
    /// Where the original stands when the item is a conflicted copy, and `nil` for any other item.
    public var conflictedCopyOf: ConflictedCopyOriginal?

    public init(
        tags: [String] = [], properties: JSONObject = [:], links: [LinkGroup] = [], headings: [MarkdownHeading] = [],
        version: Int64 = 0, conflictedCopyOf: ConflictedCopyOriginal? = nil, linksAreUnread: Bool = false
    ) {
        self.version = version
        self.conflictedCopyOf = conflictedCopyOf
        self.tags = tags
        self.properties = properties
        self.links = links
        self.linksAreUnread = linksAreUnread
        self.headings = headings
    }

    public var isFavourite: Bool { tags.contains(Self.favouriteTag) }

    /// The tags the person sees as tags: the favourite tag is the star's, not a label.
    public var shownTags: [String] { tags.filter { $0 != Self.favouriteTag } }
}

/// One message of a conversation: a row of its messages table.
public struct ConversationMessage: Hashable, Sendable, Identifiable {
    public var id: String
    public var author: String
    /// What the message says, or `nil` for a message that is only an attachment.
    public var text: String?
    /// When it was sent, or `nil` where the row holds no time that can be read.
    public var sentAt: Date?
    /// The file the message carries.
    public var attachment: RelatedItem?

    public init(id: String, author: String, text: String?, sentAt: Date?, attachment: RelatedItem? = nil) {
        self.id = id
        self.author = author
        self.text = text
        self.sentAt = sentAt
        self.attachment = attachment
    }
}

/// A page of a conversation's messages, oldest first.
public struct MessagePage: Hashable, Sendable {
    public var messages: [ConversationMessage]
    /// What to pass as `after` for the next page, or `nil` when there are no more.
    public var next: String?

    public init(messages: [ConversationMessage], next: String? = nil) {
        self.messages = messages
        self.next = next
    }
}

/// A page of a table item's rows, in the table's own order, under the columns the item declares.
public struct TablePage: Hashable, Sendable {
    public struct Row: Hashable, Sendable, Identifiable {
        public var id: String
        /// The row's cells, in the order of the page's columns.
        public var cells: [CardCell]

        public init(id: String, cells: [CardCell]) {
            self.id = id
            self.cells = cells
        }
    }

    public var columns: [CardTable.Column]
    public var rows: [Row]
    /// What to pass as `after` for the next page, or `nil` when there are no more.
    public var next: String?

    public init(columns: [CardTable.Column], rows: [Row], next: String? = nil) {
        self.columns = columns
        self.rows = rows
        self.next = next
    }
}

/// Reads what the item pages show beyond an item's row.
///
/// It changes nothing.
@MainActor
public protocol ItemReading: AnyObject, Sendable {
    /// The item's tags, links and headings, and the properties named in `properties` (or every property it holds, for
    /// ``ItemDetail/everyProperty``); `nil` where the copy holds no such item.
    func detail(of itemID: String, properties: [String]) async throws -> ItemDetail?
    /// The tags of each item in `itemIDs` the copy holds, the favourite tag included, read together in one read.
    func tags(of itemIDs: [String]) async throws -> [String: [String]]
    /// The ID of the item that holds a recording's transcript (a `text/vtt` file with a `derived-from` edge to the
    /// recording), or `nil` where it has none. The caller reads the file through ``ItemFileAccess``. While the copy
    /// downloads everything again it waits for the links to be read.
    func transcriptItem(of recordingID: String) async throws -> String?
    /// A page of the messages of a conversation, at most `limit`, after the `next` of the page before.
    func messages(of conversationID: String, after cursor: String?, limit: Int) async throws -> MessagePage
    /// A page of the rows of a table item, at most `limit`, after the `next` of the page before; a table that declares
    /// no columns has none. Throws for a table the copy does not hold, and for one in the Bin, whose rows the Marfa
    /// does not give.
    func tableRows(of tableID: String, after cursor: String?, limit: Int) async throws -> TablePage
}

/// A heading of a Markdown text.
public struct MarkdownHeading: Hashable, Sendable {
    /// 1 to 6, the number of its `#` marks.
    public var level: Int
    /// Its words as the text shows them, without the Markdown that marks them up.
    public var text: String

    public init(level: Int, text: String) {
        self.level = level
        self.text = text
    }
}

/// The headings of a Markdown text.
public enum MarkdownHeadings {
    /// The most headings read from one text.
    public static let most = 200

    /// The headings of `markdown` in order: the lines that start with one to six `#` and a space, outside fenced code.
    ///
    /// It reads the text and never changes it. A closing run of `#` is not part of the heading, and an empty heading is
    /// left out.
    public static func of(_ markdown: String) -> [MarkdownHeading] {
        var headings: [MarkdownHeading] = []
        var fence: Substring?
        for line in markdown.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let trimmed = line.drop { $0 == " " }
            // Four spaces or more make indented code, which opens no fence and holds no heading.
            guard line.count - trimmed.count <= 3 else { continue }
            if let opened = fence {
                if Self.closes(opened, line: trimmed) { fence = nil }
                continue
            }
            if let marker = Self.fenceMarker(of: trimmed) {
                fence = marker
                continue
            }
            guard let heading = heading(in: trimmed) else { continue }
            headings.append(heading)
            if headings.count == most { break }
        }
        return headings
    }

    private static func fenceMarker(of line: Substring) -> Substring? {
        guard let mark = line.first, mark == "`" || mark == "~" else { return nil }
        let fence = line.prefix { $0 == mark }
        guard fence.count >= 3 else { return nil }
        // The text after a backtick fence cannot hold a backtick.
        if mark == "`", line.dropFirst(fence.count).contains("`") { return nil }
        return fence
    }

    private static func closes(_ opened: Substring, line: Substring) -> Bool {
        guard let mark = opened.first else { return true }
        let run = line.prefix { $0 == mark }
        return run.count >= opened.count && line.dropFirst(run.count).allSatisfy { $0 == " " || $0 == "\t" }
    }

    private static func heading(in line: Substring) -> MarkdownHeading? {
        let hashes = line.prefix { $0 == "#" }
        guard (1...6).contains(hashes.count) else { return nil }
        let rest = line.dropFirst(hashes.count)
        guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return nil }
        var text = rest.trimmingCharacters(in: .whitespaces)
        // A closing run of `#` counts only after a space or tab, so `F#` and `Issue #12 #` keep what they name.
        if text.hasSuffix("#") {
            let body = text.reversed().drop { $0 == "#" }
            if body.isEmpty {
                text = ""
            } else if body.first == " " || body.first == "\t" {
                text = String(body.reversed()).trimmingCharacters(in: .whitespaces)
            }
        }
        guard !text.isEmpty else { return nil }
        return MarkdownHeading(level: hashes.count, text: shown(text))
    }

    /// The words of a heading's Markdown as the editor shows them, so `**Plan** for [[May trip|May]]` is "Plan for May".
    private static func shown(_ markdown: String) -> String {
        // A wiki link shows its label, or its target where it has none.
        let linked = markdown.replacing(/\[\[([^\[\]|]*)(?:\|([^\[\]]*))?\]\]/) { match in
            match.2.flatMap { $0.allSatisfy(\.isWhitespace) ? nil : $0 } ?? match.1
        }
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard let parsed = try? AttributedString(markdown: String(linked), options: options) else { return markdown }
        let text = String(parsed.characters)
        return text.isEmpty ? markdown : text
    }
}
