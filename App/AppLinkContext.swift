import ItemLinks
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
        switch ConnectionStanding(root.connection) {
        case .notSignedIn: .notSignedIn
        case .opening: .opening
        case .failed: .failed
        case .open(let instanceID, let address): .open(instanceID: instanceID, address: address)
        }
    }

    func holding(_ itemID: String) async -> LinkedItem {
        switch await CopyHolding.of(itemID, in: root.connection?.opened?.copy) {
        case .notHeld: .notHeld
        case .stillFilling: .stillFilling
        case .unreadable(let reason): .unreadable(reason: reason)
        case .held(let state): .held(state)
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
