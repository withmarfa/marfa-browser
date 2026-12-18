import BrowserCore
import BrowserDesign
import SwiftUI

/// The models for looking after the owner's Marfa, and the list of its sections.
///
/// The models of every page are built. The views of Overview, You, Sign-ins, Apps, Keys and Storage are too; the other
/// sections show a placeholder.
public enum OwnerPages {
    /// The commands the owner pages add.
    public static let commands: [BrowserCommand] = []

    /// Every section of Your Marfa, in the order its list shows them, with its group and its symbol.
    public static let places: [YourMarfaPlace] = [
        YourMarfaPlace(.overview, title: Words.sectionOverview.string, group: .overview, symbol: nil),
        place(.types, Words.sectionTypes, .whatItHolds, .types),
        place(.tags, Words.sectionTags, .whatItHolds, .tag),
        place(.plugins, Words.sectionPlugins, .whatConnects, .plugin),
        place(.hosts, Words.sectionHosts, .whatConnects, .host),
        place(.folders, Words.sectionFolders, .whatConnects, .folder),
        place(.webhooks, Words.sectionWebhooks, .whatConnects, .webhook),
        place(.you, Words.sectionYou, .whoGetsIn, .person),
        place(.signIns, Words.sectionSignIns, .whoGetsIn, .signIns),
        place(.apps, Words.sectionApps, .whoGetsIn, .gallery),
        place(.keys, Words.sectionKeys, .whoGetsIn, .key),
        place(.backups, Words.sectionBackups, .howItRuns, .history),
        place(.storage, Words.sectionStorage, .howItRuns, .server),
        place(.settings, Words.sectionSettings, .howItRuns, .gear),
        place(.activity, Words.sectionActivity, .howItRuns, .activity),
        place(.jobs, Words.sectionJobs, .howItRuns, .jobs),
        place(.thisMac, Words.sectionThisMac, .howItRuns, .window),
    ]

    private static func place(
        _ section: YourMarfaSection, _ title: Words, _ group: YourMarfaGroup, _ symbol: Symbol
    ) -> YourMarfaPlace {
        YourMarfaPlace(section, title: title.string, group: group, symbol: symbol.systemName)
    }

    /// The sections the owner pages cover.
    static var sections: [YourMarfaSection] { places.map(\.section) }

    /// What a section is called, as its page would title it.
    static func title(of section: YourMarfaSection) -> String {
        places.first { $0.section == section }?.title ?? Words.sectionOther.string
    }

    /// What a section with no page yet says, in place of a page.
    static func unbuiltDetail() -> String {
        Words.sectionUnbuilt.string
    }

    /// The content of one section whose page is not built: a note that names it and says where to find the same thing
    /// for now.
    @MainActor
    public static func placeholder(for section: YourMarfaSection) -> AnyView {
        AnyView(
            PageContainer(.yourMarfa) {
                EmptyView()
            } message: {
                EmptyState(Text(verbatim: title(of: section)), detail: Text(verbatim: unbuiltDetail()))
            })
    }
}
