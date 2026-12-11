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
    static let sections: [YourMarfaSection] = [
        .overview, .types, .signIns, .appsAndKeys, .plugins, .health, .folders,
    ]

    /// What a section is called, as its page would title it.
    static func title(of section: YourMarfaSection) -> String {
        switch section {
        case .overview: Words.sectionOverview.string
        case .types: Words.sectionTypes.string
        case .signIns: Words.sectionSignIns.string
        case .appsAndKeys: Words.sectionAppsAndKeys.string
        case .plugins: Words.sectionPlugins.string
        case .health: Words.sectionHealth.string
        case .folders: Words.sectionFolders.string
        default: Words.sectionOther.string
        }
    }

    /// What a section with no page yet says, in place of a page.
    static func unbuiltDetail() -> String {
        Words.sectionUnbuilt.string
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
