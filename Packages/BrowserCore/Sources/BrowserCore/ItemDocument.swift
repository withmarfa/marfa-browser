/// The title and text of one item, as it was read.
public struct ItemText: Hashable, Sendable {
    public var id: String
    /// The item's name, or `nil` when it has none.
    public var title: String?
    /// The item's Markdown, exactly as the item holds it, or `nil` when it has none.
    public var body: String?
    /// The version the title and body were read at.
    ///
    /// A save names it.
    public var version: Int64
    /// Whether a connector holds the item read only.
    ///
    /// This is advice: a save is not refused for it.
    public var readOnly: Bool
    /// Whether the item's type has a field for its title, so the item has a title to show and save.
    ///
    /// It is `true` while the type is not known yet, so the title shows until the type says it has none.
    public var hasTitleField: Bool

    public init(
        id: String, title: String?, body: String?, version: Int64, readOnly: Bool = false, hasTitleField: Bool = true
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.version = version
        self.readOnly = readOnly
        self.hasTitleField = hasTitleField
    }
}

/// A change to an item's title or text.
///
/// A part left `nil` is not sent.
public struct DocumentEdit: Hashable, Sendable {
    public var title: String?
    public var body: String?

    public init(title: String? = nil, body: String? = nil) {
        self.title = title
        self.body = body
    }

    /// Whether the edit changes nothing.
    public var isEmpty: Bool { title == nil && body == nil }
}

/// An edit that is not sent and not kept in the queue, with the words that say why.
///
/// It carries the text, so whoever holds it can keep it where the person can get it back.
public struct UnsentEdit: Hashable, Sendable {
    public var edit: DocumentEdit
    /// Why the edit was not sent, in words to show the person.
    public var reason: String

    public init(edit: DocumentEdit, reason: String) {
        self.edit = edit
        self.reason = reason
    }
}

/// What became of a save.
///
/// Every case either holds the person's text safe or hands it back. No case drops it.
public enum SaveOutcome: Hashable, Sendable {
    /// The server took the edit, and the item is now at this version.
    ///
    /// The version is the one this write produced, never a later one: a change made after it, by another writer or
    /// another window, reaches the editor through ``ItemDocument/updates()``. An editor raises the version it bases
    /// its next save on only to this one, so it never skips over a change it has not seen.
    case saved(version: Int64)
    /// The edit is kept in the working copy's queue and goes out when the Marfa is reachable. It is not lost, and
    /// ``ItemDocument/settlements()`` reports the server's answer when it comes.
    case queued
    /// The server applied the edit over changes made since, field by field.
    case merged(version: Int64, fields: [String])
    /// The server kept its own value of a field the edit sent and wrote the edit's value to a new item, a conflicted
    /// copy, so both texts exist.
    ///
    /// `fields` names each colliding field by the item type's names. `copied` is the part of the edit that went to the
    /// copy; the item took the rest of the edit at `version`, the version the write made. When the answer does not say
    /// which fields went to the copy, or gives no version, `copied` is the whole edit.
    case keptAsCopy(copyID: String, fields: [String], copied: DocumentEdit, version: Int64)
    /// The edit is held and not sent until something changes, such as the person's sign-in. The text is in the value.
    case held(UnsentEdit)
    /// The server refused the edit. The text is in the value, to show the person and keep.
    case refused(UnsentEdit)
}

/// The answer to a queued save that came after ``ItemDocument/save(_:readAt:)`` returned.
public struct SaveSettlement: Hashable, Sendable {
    /// The edit that was saved.
    public var edit: DocumentEdit
    /// What became of it.
    ///
    /// It is never ``SaveOutcome/queued``.
    public var outcome: SaveOutcome

    public init(edit: DocumentEdit, outcome: SaveOutcome) {
        self.edit = edit
        self.outcome = outcome
    }
}

/// Reads and writes the title and text of one item.
///
/// The editor host works only through this.  The data layer implements it over the working copy.
public protocol ItemDocument: Sendable {
    /// The item's ID.
    var id: String { get }

    /// The item as it is now, with the version a save must name. `nil` when the copy does not hold the item.
    func read() async throws -> ItemText?

    /// Saves only what `edit` names, based on the version the editor read.
    ///
    /// The edit is kept before this returns: in the queue, or answered by the server. It throws only for an edit that
    /// could not be kept anywhere, and then the caller still holds the text.
    func save(_ edit: DocumentEdit, readAt version: Int64) async throws -> SaveOutcome

    /// The item each time it changes, whoever changed it.
    func updates() -> AsyncStream<ItemText>

    /// The server's answers to saves that were queued, as they arrive, so a refusal after the fact reaches the editor.
    ///
    /// An editor holds the stream from before its first save: the answer to a save queued while no stream is held can
    /// reach no editor.
    func settlements() -> AsyncStream<SaveSettlement>
}

/// Where the editor gets its documents from.
public protocol ItemDocumentSource: Sendable {
    /// The document of the item `id`.
    ///
    /// Each call can return a new document whose ``ItemDocument/settlements()`` reports only the saves made through
    /// it, so an editor keeps one document for as long as it shows the item.
    func document(for id: String) -> any ItemDocument
}
