import BrowserCore
import SwiftUI

/// The browser's window: the sidebar, the lists and the item structure.
///
/// The app shows one of these for each window and passes it the services it composed. The shell draws what it is given
/// and depends on no other package of the app.
public struct BrowserShellView: View {
    private let services: BrowserServices

    public init(services: BrowserServices) {
        self.services = services
    }

    public var body: some View {
        ContentUnavailableView(
            "Marfa Browser", systemImage: "tray.full",
            description: Text("Nothing here yet. The browser is being built."))
    }
}

/// What the shell offers beyond the foundation.
public enum BrowserShell {
    /// The commands the shell adds.
    ///
    /// The app lists them with every package's commands.
    public static let commands: [BrowserCommand] = []
}
