import BrowserCore
import Marfa
import MarfaConnection
import OwnerPages

/// How the copy's sync shows on the Your Marfa pages, read from the package's mapping, which the account also reads.
extension SyncStatus: @retroactive OwnerSync {
    public var state: OwnerConnection {
        MarfaAccount.ownerConnection(connection, lastCaughtUp: lastCaughtUp)
    }

    public var unsentCount: Int { counts.unsent }
}
