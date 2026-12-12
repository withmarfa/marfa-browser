import Marfa
import MarfaConnection
import OwnerPages

/// How the copy's sync shows on the Overview: the connection, read as the owner pages need it.
///
/// A copy that is still filling has not answered yet, so it is opening; one that cannot reach the Marfa, or could not fill,
/// is not answering. The App target makes this link, because the packages cannot depend on each other.
extension SyncStatus: @retroactive OwnerSync {
    public var state: OwnerConnection {
        switch connection {
        case .local, .following:
            .connected
        case .connecting, .needsHydration(nil):
            .opening
        case .keyRefused:
            .signedOut
        case .needsHydration, .offline, .stopped, .closed:
            .notAnswering(lastAnswered: lastCaughtUp)
        }
    }

    public var unsentCount: Int { counts.unsent }
}
