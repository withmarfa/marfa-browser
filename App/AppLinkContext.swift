import ItemLinks
import Marfa
import MarfaConnection
import SwiftUI

/// Answers the link router from the app's connection, so `ItemLinks` depends on neither the data layer nor the app.
@MainActor
final class AppLinkContext: ItemLinkContext {
    private unowned let root: AppRoot

    init(root: AppRoot) {
        self.root = root
    }

    var standing: LinkStanding {
        guard let connection = root.connection else { return .notSignedIn }
        switch connection.state {
        case .needsSignIn: return .notSignedIn
        // An idle connection is about to open: the window opens it as it appears.
        case .idle, .connecting: return .opening
        case .failed: return .failed
        case .open(let instance, _): return .open(instanceID: instance.id, address: instance.address)
        }
    }

    func holding(_ itemID: String) async -> LinkedItem {
        guard case .open(_, let copy) = root.connection?.state else { return .notHeld }
        do {
            let found = try await copy.items.get([itemID], includingBin: true)
            if let item = found.rows.first { return .held(item.state) }
            return found.completeness == .partial ? .stillFilling : .notHeld
        } catch {
            // `get` answers while the copy fills and says so, so an error is a read that failed.
            return .unreadable(reason: Connection.reason(for: error))
        }
    }
}

extension View {
    /// Shows why a `marfa://` link opened nothing, and the first-launch offer to open such links in this app.
    func linkAlerts(of root: AppRoot) -> some View {
        itemLinkAlerts(root.linkRouter)
    }

    /// Makes this browser window one that takes `marfa://` links, so a link opens in the window used last.
    func takesLinks(of root: AppRoot) -> some View {
        takesItemLinks(root.linkRouter.windows)
    }
}
