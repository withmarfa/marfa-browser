import Foundation
import Marfa

/// Where the app's connection stands, as a link needs to know it.
public enum LinkStanding: Sendable, Equatable {
    /// The person has not signed in.
    case notSignedIn
    /// The sign-in or the copy is still opening.
    case opening
    /// The copy could not be opened.
    case failed
    /// The copy is open: the Marfa's instance ID and the address the app reaches it at.
    case open(instanceID: String, address: URL)
}

/// What the open copy holds of the item a link names.
public enum LinkedItem: Sendable, Equatable {
    /// The copy does not hold the item.
    case notHeld
    /// The copy is still filling, so it may yet hold the item.
    case stillFilling
    /// The copy could not be read, for this reason in the person's words.
    case unreadable(reason: String)
    /// The copy holds the item in this state.
    case held(ItemState)
}

/// What the router asks of the app about the Marfa it has open.
///
/// The app answers it from its connection, so this package depends on neither the data layer nor the app.
@MainActor
public protocol ItemLinkContext: AnyObject {
    var standing: LinkStanding { get }

    /// What the open copy holds of `itemID`, without reading from the server.
    func holding(_ itemID: String) async -> LinkedItem
}
