import Foundation
import Observation

/// The one question the app asks, on its first launch, about where Marfa links open.
///
/// If another app is the default for `marfa://` links, the app offers once to take them over. It never sets itself as
/// the default without being asked, and it remembers on this Mac that it asked, whatever the answer.
@MainActor @Observable
public final class DefaultLinkOffer {
    /// An offer waiting for the person's answer.
    public struct Pending: Equatable, Sendable {
        /// What the app that opens Marfa links now is called.
        public let otherApp: String
    }

    /// The `UserDefaults` key that says the first launch has been dealt with.
    public static let askedKey = "links.defaultOfferMade"

    public private(set) var pending: Pending?

    @ObservationIgnored private let workspace: any LinkWorkspace
    @ObservationIgnored private let defaults: UserDefaults

    public init(workspace: any LinkWorkspace, defaults: UserDefaults) {
        self.workspace = workspace
        self.defaults = defaults
    }

    /// Makes the offer on the first launch only, and only when another app holds Marfa links.
    public func offerOnFirstLaunch() {
        guard !defaults.bool(forKey: Self.askedKey) else { return }
        defaults.set(true, forKey: Self.askedKey)
        guard let current = workspace.defaultApp(), current.standardizedFileURL != workspace.ownApp.standardizedFileURL
        else { return }
        pending = Pending(otherApp: workspace.candidate(for: current).name)
    }

    /// Asks macOS to open Marfa links in this app.
    public func accept() async {
        pending = nil
        try? await workspace.setDefault(workspace.ownApp)
    }

    /// Leaves the default as it is.
    public func decline() {
        pending = nil
    }
}
