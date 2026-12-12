import Foundation

/// Where the browser is: what a window shows, and which place on its bar is current.
///
/// A place holds only identifiers, so it can be saved with a window and compared. Whoever draws a place reads what it
/// stands for from the data layer.
public enum Place: Hashable, Sendable, Codable {
    /// The start page.
    case home
    /// Every item, in both tiers.
    case allItems
    /// The items the person chose to keep.
    case library
    /// The items that arrived from other sources.
    case feed
    /// Items of one type, with every type beneath it. The value is the type identifier, such as `core.note`.
    case type(String)
    /// Items that carry one tag.
    case tag(String)
    /// The members of one collection. The value is the collection's item ID.
    case collection(String)
    /// The items of one saved view. The value is the view's item ID.
    case view(String)
    /// Views while the Marfa has no saved view, which says what a view is. Once there is one, the first view shows
    /// in its place.
    case views
    /// Items that were deleted and not yet removed for good.
    case bin
    /// The owner's pages for looking after the Marfa.
    case yourMarfa(YourMarfaSection)
}

/// A page of Your Marfa, the owner's pages that open from the Marfa mark.
///
/// A section is a name, so another package can add one with a static value of its own.
public struct YourMarfaSection: Hashable, Sendable, Codable, RawRepresentable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// The first page of Your Marfa.
    public static let overview = YourMarfaSection(rawValue: "overview")
    /// The types of items and their fields.
    public static let types = YourMarfaSection(rawValue: "types")
    /// The tags the items carry.
    public static let tags = YourMarfaSection(rawValue: "tags")
    /// The plugins that connect the Marfa to other services.
    public static let plugins = YourMarfaSection(rawValue: "plugins")
    /// The connector hosts the Marfa talks to.
    public static let hosts = YourMarfaSection(rawValue: "hosts")
    /// The synced folders.
    public static let folders = YourMarfaSection(rawValue: "folders")
    /// The webhooks that send the Marfa's events out.
    public static let webhooks = YourMarfaSection(rawValue: "webhooks")
    /// The owner's profile, passkeys and password.
    public static let you = YourMarfaSection(rawValue: "you")
    /// The sign-ins to the Marfa.
    public static let signIns = YourMarfaSection(rawValue: "sign-ins")
    /// The approved apps and agents.
    public static let apps = YourMarfaSection(rawValue: "apps")
    /// The API keys and their sources.
    public static let keys = YourMarfaSection(rawValue: "keys")
    /// The backups of the Marfa.
    public static let backups = YourMarfaSection(rawValue: "backups")
    /// The storage the Marfa uses, and the files it keeps.
    public static let storage = YourMarfaSection(rawValue: "storage")
    /// The settings of the Marfa.
    public static let settings = YourMarfaSection(rawValue: "settings")
    /// The audit log of what has happened in the Marfa.
    public static let activity = YourMarfaSection(rawValue: "activity")
    /// The jobs the Marfa runs.
    public static let jobs = YourMarfaSection(rawValue: "jobs")
    /// The programs Marfa Browser installed on this Mac: Marfa and the connector host.
    public static let thisMac = YourMarfaSection(rawValue: "this-mac")
}

/// The five groups Your Marfa's sections fall into, in the order its list shows them.
public enum YourMarfaGroup: CaseIterable, Hashable, Sendable {
    /// The overview, on its own.
    case overview
    /// What the Marfa holds: its types and tags.
    case whatItHolds
    /// What the Marfa connects to: plugins, hosts, folders and webhooks.
    case whatConnects
    /// Who gets in: the owner, sign-ins, apps and keys.
    case whoGetsIn
    /// How the Marfa runs: backups, storage, settings, activity, jobs and this Mac.
    case howItRuns

    /// The group's heading in the list of sections.
    public var title: String {
        switch self {
        case .overview: ""
        case .whatItHolds: Words.yourMarfaGroupWhatItHolds.string
        case .whatConnects: Words.yourMarfaGroupWhatConnects.string
        case .whoGetsIn: Words.yourMarfaGroupWhoGetsIn.string
        case .howItRuns: Words.yourMarfaGroupHowItRuns.string
        }
    }
}
