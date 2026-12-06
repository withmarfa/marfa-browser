import Marfa
import Observation

/// One list of items, read a page at a time.
///
/// The shell draws a list from this protocol and the data layer implements it over `LiveList`. The listing knows every
/// ID the query selects and reads a row only when a view asks for it, so what it costs follows the screen and not the
/// list. Nothing reads a whole list.
///
/// A listing is `Observable`: a view that reads a member is redrawn when it changes.
@MainActor
public protocol ItemListing: AnyObject, Observable {
    /// What the listing selects and how it orders it.
    var query: ItemQuery { get }

    /// How many items the query selects.
    var count: Int { get }

    /// Whether the copy was whole when the IDs were read: `.partial` before the first read and while the copy fills,
    /// and `.stale` when the server's log no longer reaches it.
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

    /// Tells the listing which indices are on screen, so it reads their rows ahead of the view asking.
    func prefetch(_ visible: Range<Int>)

    /// Replaces the query. The listing clears and reads its IDs again at once.
    func change(to query: ItemQuery)

    /// Reads now, and returns after a read that began after this call.
    func refresh() async
}

/// Where the shell gets its listings from.
@MainActor
public protocol ItemListingSource: AnyObject {
    /// A listing of the items `query` selects, which stays current until it is released.
    func listing(for query: ItemQuery) -> any ItemListing
}
