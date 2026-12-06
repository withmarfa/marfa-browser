import Marfa

/// How the open Marfa is reached, in the few states the shell shows.
enum LinkState: Hashable {
    /// The server is reached, or the copy has no server to follow.
    case online
    /// The copy is asking its server, or catching up with it.
    case connecting
    /// The server cannot be reached for now. Changes are kept and sent when it can.
    case offline
    /// The copy has stopped following and asking again will not clear it.
    case stopped
    /// The server refused the key or the sign-in.
    case signInRefused

    init(_ connection: CopyConnection) {
        switch connection {
        case .local, .following: self = .online
        case .connecting, .needsHydration: self = .connecting
        case .offline, .closed: self = .offline
        case .stopped: self = .stopped
        case .keyRefused: self = .signInRefused
        }
    }

    /// Whether what only the server can do, such as deleting for good, can be asked.
    var canAskServer: Bool { self == .online }
}
