import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI

/// The pages for looking after the owner's Marfa: its types, sign-ins, apps and keys, plugins, health and folders.
public enum OwnerPages {
    /// The commands the owner pages add.
    ///
    /// The app lists them with every package's commands.
    public static let commands: [BrowserCommand] = []

    /// The sections the pages offer, in the order the sidebar lists them.
    public static let sections: [YourMarfaSection] = [
        .overview, .types, .signIns, .appsAndKeys, .plugins, .health, .folders,
    ]

    /// The content of one section. `server` is the Marfa the owner is signed in to, or `nil` while none is open.
    @MainActor
    public static func pane(for section: YourMarfaSection, server: Server?) -> AnyView {
        AnyView(
            PageContainer {
                EmptyState(
                    Text("Your Marfa", bundle: .module),
                    detail: Text("The \(section.rawValue) page is being built.", bundle: .module)
                )
                // The page's whole height, less the room the container keeps under it, so the message sits mid-page.
                .containerRelativeFrame(.vertical) { height, _ in max(0, height - Spacing.step24) }
            })
    }
}
