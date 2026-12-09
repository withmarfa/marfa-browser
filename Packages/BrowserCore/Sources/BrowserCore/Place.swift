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
    /// Types and their fields.
    public static let types = YourMarfaSection(rawValue: "types")
    /// The owner's profile, passkeys, password and sign-ins.
    public static let signIns = YourMarfaSection(rawValue: "sign-ins")
    /// Approved apps and agents, keys and sources.
    public static let appsAndKeys = YourMarfaSection(rawValue: "apps-and-keys")
    /// Plugins, connectors and connector hosts.
    public static let plugins = YourMarfaSection(rawValue: "plugins")
    /// What needs attention, usage, jobs, backups, archives, updates, settings, the audit log, webhooks and telemetry.
    public static let health = YourMarfaSection(rawValue: "health")
    /// Synced folders.
    public static let folders = YourMarfaSection(rawValue: "folders")
}
