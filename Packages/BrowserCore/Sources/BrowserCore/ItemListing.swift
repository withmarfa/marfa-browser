import Foundation
import Marfa
import Observation

/// One list of items, read a page at a time.
///
/// The shell draws a list from this protocol and the data layer implements it over `LiveList`. The listing knows every
/// ID the query selects and reads a row only when a view asks for it, so what it costs follows the screen and not the
/// list. Nothing reads a whole list.
///
/// A long list lists its first rows before it has read every ID. ``isListingMore`` says so.
///
/// A listing is `Observable`: a view that reads a member is redrawn when it changes.
@MainActor
public protocol ItemListing: AnyObject, Observable {
    /// What the listing selects and how it orders it.
    var query: ItemQuery { get }

    /// How many items the listing holds: all of them for a list the copy answers, once ``isListingMore`` is `false`,
    /// and the items read so far for a list read a page at a time.
    var count: Int { get }

    /// How many items the query selects, or `nil` while that is not known, so a title shows no number rather than a
    /// partial one: a list read a page at a time that has not reached its last page, and a list the copy answers
    /// while the copy is still filling or only the list's first rows are listed.
    var total: Int? { get }

    /// Whether the copy was whole when the IDs were read: `.partial` before every ID is read for the first time and
    /// while the copy fills, and `.stale` when the server's log no longer reaches it.
    var completeness: Completeness { get }

    /// Whether the IDs are being read for the first time or again.
    var isLoading: Bool { get }

    /// Why the last read failed, and `nil` once a read succeeds. The rows already read stay.
    var error: (any Error)? { get }

    /// What the copy is doing with its server.
    var connection: CopyConnection { get }

    /// The ID at `index`, or `nil` past the end of the list.
    func id(at index: Int) -> String?

    /// The row at `index`, or `nil` before it is read or past the end of the list.
    ///
    /// Asking for a row that is not read yet reads it, with the rows around it, and the listing changes when they
    /// arrive.
    func row(at index: Int) -> ItemRow?

    /// The version of the item at `index` as the listing read it, or `nil` before its row is read or past the end.
    ///
    /// A delete for good names the version the person was shown, so the server refuses an item that changed since.
    func version(at index: Int) -> Int64?

    /// The row's ``ItemRow/updated`` at `index` as the listing read it, which in the Bin is when the item was deleted,
    /// or `nil` before its row is read or past the end.
    ///
    /// Unlike ``row(at:)``, it reads nothing.
    func updated(at index: Int) -> Date?

    /// Whether the list has more items than it has read: a list read a page at a time that has not reached its last
    /// page. ``count`` then counts only the items read so far, and ``total`` is `nil`.
    var hasMore: Bool { get }

    /// Tells the listing which indices are on screen, so it reads their rows ahead of the view asking.
    func prefetch(_ visible: Range<Int>)

    /// Replaces the query. The listing clears and reads its IDs again at once.
    func change(to query: ItemQuery)

    /// Reads now, and returns after a read that began after this call.
    func refresh() async
}

extension ItemListing {
    /// ``count`` for a list that holds every item of a whole copy, and `nil` for one with more to read or read from a
    /// copy that is filling, whose count can fall as well as rise.
    public var total: Int? { hasMore || completeness == .partial ? nil : count }

    /// Whether a read under way can list more items, as when a long list has listed only its first rows.
    ///
    /// What acts on the whole list, or on its last row, waits for `false`.
    public var isListingMore: Bool { isLoading && completeness == .partial }
}

/// Where the shell gets its listings from.
@MainActor
public protocol ItemListingSource: AnyObject {
    /// A listing of the items `query` selects, which stays current until it is released.
    func listing(for query: ItemQuery) -> any ItemListing

    /// A listing of what `place` is about, narrowed by `query`.
    ///
    /// The shell asks this for ``Place/bin``, which lists the Marfa's own Bin, read a page at a time, and not the items
    /// the copy holds in the Bin.
    func listing(for place: Place, narrowedBy query: ItemQuery) -> any ItemListing
}
