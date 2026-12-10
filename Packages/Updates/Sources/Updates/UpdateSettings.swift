import Foundation

/// What decides whether the app updates itself, and which versions it may be offered.
///
/// It is pure, so a test can run it.
enum UpdateSettings {
    /// The `Info.plist` keys Sparkle reads.
    ///
    /// The build settings `UPDATE_FEED_URL` and `UPDATE_PUBLIC_KEY` fill them
    /// through `Config/Local.xcconfig`, so a build without that file carries neither.
    static let feedKey = "SUFeedURL"
    static let publicKeyKey = "SUPublicEDKey"
    /// The defaults key for the person's choice to be offered beta versions.
    ///
    /// It stays on this Mac.
    static let betaKey = "betaVersions"
    /// The channel a release candidate's appcast item is in.
    static let betaChannel = "beta"

    /// Whether this build updates itself: it has both a feed and a key to check what the feed offers.
    static func isConfigured(in info: [String: Any]?) -> Bool {
        [feedKey, publicKeyKey].allSatisfy { key in
            guard let value = info?[key] as? String else { return false }
            return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// The channels besides the default one that the updater may look in.
    static func allowedChannels(betaIsOn: Bool) -> Set<String> {
        betaIsOn ? [betaChannel] : []
    }
}
