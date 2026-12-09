/// Whether an open document's item is still there to edit.
public enum DocumentPresence: Hashable, Sendable {
    /// The item is held and can be saved to.
    case here
    /// The copy has not fetched the item yet, as when the app opens before the first fill has reached it.
    case notHereYet
    /// Reading the item failed for a reason other than the item missing, so the page can say what failed.
    case unavailable(reason: String)
    /// The item is in the Bin. Text typed meanwhile can be saved to it once it is restored.
    case inBin
    /// The item was deleted for good, or is no longer held. Text the person has not saved is theirs to keep.
    case gone
}

/// A document that says when its item goes to the Bin, goes away or has not arrived, which ``ItemDocument/read()``
/// alone cannot say.
public protocol DocumentPresenceReporting: ItemDocument {
    /// Where the item stands now, and again each time that changes.
    func presence() -> AsyncStream<DocumentPresence>
}
