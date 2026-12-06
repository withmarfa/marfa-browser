import BrowserCore
import Foundation

/// Sends a `marfa://` link to the place it names.
@MainActor
public final class ItemLinkRouter {
    private let navigation: NavigationHub

    public init(navigation: NavigationHub) {
        self.navigation = navigation
    }

    /// Acts on `url` when it is a link to Marfa, and says whether it did.
    ///
    /// The app calls this for every URL it is asked to open. A link that is not for Marfa, or that this does not
    /// understand yet, is left alone and the answer is `false`.
    @discardableResult
    public func handle(_ url: URL) -> Bool {
        false
    }
}

/// What the links package adds beyond the foundation.
public enum ItemLinks {
    /// The commands the links package adds.
    ///
    /// The app lists them with every package's commands.
    public static let commands: [BrowserCommand] = []
}
