import Foundation
import Marfa

/// Where a connection stands, as a `marfa://` link reads it.
public enum ConnectionStanding: Sendable, Equatable {
    /// No Marfa is open, or the Marfa wants the person to sign in.
    case notSignedIn
    /// The sign-in or the copy is still opening.
    case opening
    /// The copy could not be opened.
    case failed
    /// The copy is open: the Marfa's instance ID and the address the app reaches it at.
    case open(instanceID: String, address: URL)

    /// Where `connection` stands, or ``notSignedIn`` with no connection.
    @MainActor
    public init(_ connection: Connection?) {
        guard let connection else {
            self = .notSignedIn
            return
        }
        self.init(connection.state)
    }

    init(_ state: Connection.State) {
        switch state {
        case .needsSignIn: self = .notSignedIn
        // An idle connection is about to open: the window opens it as it appears.
        case .idle, .connecting: self = .opening
        case .failed: self = .failed
        case .open(let instance, _): self = .open(instanceID: instance.id, address: instance.address)
        }
    }
}

/// What an open copy holds of one item, read from the copy alone, never from the server.
public enum CopyHolding: Sendable, Equatable {
    /// The copy does not hold the item, or no copy is open.
    case notHeld
    /// The copy is still filling, so it may yet hold the item.
    case stillFilling
    /// The copy could not be read, for this reason in the person's words.
    case unreadable(reason: String)
    /// The copy holds the item in this state, the Bin's included.
    case held(ItemState)

    /// What `copy` holds of `itemID`.
    public static func of(_ itemID: String, in copy: WorkingCopy?) async -> CopyHolding {
        guard let copy else { return .notHeld }
        do {
            return CopyHolding(found: try await copy.items.get([itemID], includingBin: true))
        } catch {
            // `get` answers while the copy fills and says so, so an error is a read that failed.
            return .unreadable(reason: Connection.reason(for: error))
        }
    }

    init(found: Rows<Item>) {
        if let item = found.rows.first {
            self = .held(item.state)
        } else {
            self = found.completeness == .partial ? .stillFilling : .notHeld
        }
    }
}
