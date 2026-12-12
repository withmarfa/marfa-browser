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
        YourMarfaPlace(.types, title: Words.sectionTypes.string, group: .whatItHolds, symbol: "cube"),
        YourMarfaPlace(.tags, title: Words.sectionTags.string, group: .whatItHolds, symbol: "tag"),
        YourMarfaPlace(
            .plugins, title: Words.sectionPlugins.string, group: .whatConnects, symbol: "puzzlepiece.extension"),
        YourMarfaPlace(.hosts, title: Words.sectionHosts.string, group: .whatConnects, symbol: "server.rack"),
        YourMarfaPlace(.folders, title: Words.sectionFolders.string, group: .whatConnects, symbol: "folder"),
        YourMarfaPlace(
            .webhooks, title: Words.sectionWebhooks.string, group: .whatConnects, symbol: "bolt.horizontal"),
        YourMarfaPlace(.you, title: Words.sectionYou.string, group: .whoGetsIn, symbol: "person"),
        YourMarfaPlace(.signIns, title: Words.sectionSignIns.string, group: .whoGetsIn, symbol: "person.badge.key"),
        YourMarfaPlace(.apps, title: Words.sectionApps.string, group: .whoGetsIn, symbol: "square.grid.2x2"),
        YourMarfaPlace(.keys, title: Words.sectionKeys.string, group: .whoGetsIn, symbol: "key"),
        YourMarfaPlace(
            .backups, title: Words.sectionBackups.string, group: .howItRuns, symbol: "externaldrive.badge.timemachine"),
        YourMarfaPlace(.storage, title: Words.sectionStorage.string, group: .howItRuns, symbol: "internaldrive"),
        YourMarfaPlace(.settings, title: Words.sectionSettings.string, group: .howItRuns, symbol: "gearshape"),
        YourMarfaPlace(
            .activity, title: Words.sectionActivity.string, group: .howItRuns, symbol: "clock.arrow.circlepath"),
        YourMarfaPlace(.jobs, title: Words.sectionJobs.string, group: .howItRuns, symbol: "gearshape.2"),
        YourMarfaPlace(.thisMac, title: Words.sectionThisMac.string, group: .howItRuns, symbol: "desktopcomputer"),
    ]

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
