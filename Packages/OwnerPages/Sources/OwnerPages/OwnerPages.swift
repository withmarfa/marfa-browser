import BrowserCore
import BrowserDesign
import SwiftUI

/// The models for looking after the owner's Marfa: its types, sign-ins, apps and keys, plugins, health and folders.
///
/// Only the pages' models are built; the views are not.
public enum OwnerPages {
    /// The commands the owner pages add.
    public static let commands: [BrowserCommand] = []

    /// The sections the owner pages cover.
    public static let sections: [YourMarfaSection] = [
        .overview, .types, .signIns, .appsAndKeys, .plugins, .health, .folders,
    ]

    /// What a section is called, as its page would title it.
    static func title(of section: YourMarfaSection) -> String {
        switch section {
        case .overview: String(localized: "Overview", bundle: .module)
        case .types: String(localized: "Types", bundle: .module)
        case .signIns: String(localized: "Sign-ins", bundle: .module)
        case .appsAndKeys: String(localized: "Apps and keys", bundle: .module)
        case .plugins: String(localized: "Plugins", bundle: .module)
        case .health: String(localized: "Health", bundle: .module)
        case .folders: String(localized: "Folders", bundle: .module)
        default: String(localized: "Your Marfa", bundle: .module)
        }
    }

    /// What a section with no page yet says, in place of a page.
    static func unbuiltDetail() -> String {
        String(
            localized: "This page isn’t built yet. For now, use your Marfa’s own web pages or the marfa command line.",
            bundle: .module)
    }

    /// The content of one section: until its page is built, a note that names it and says where the job is done.
    @MainActor
    public static func pane(for section: YourMarfaSection) -> AnyView {
        AnyView(
            PageContainer {
                EmptyView()
            } message: {
                EmptyState(Text(verbatim: title(of: section)), detail: Text(verbatim: unbuiltDetail()))
            })
    }
}
