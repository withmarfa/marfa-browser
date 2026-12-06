import BrowserCore
import Foundation
import Observation

/// Sends a `marfa://` link to the item it names.
///
/// It never writes and never signs in. A link opens an item through ``NavigationHub``, with the opening the person
/// chose, or says in plain words why it opens nothing. Only the latest link counts: a newer one replaces one still
/// waiting for the copy.
@MainActor @Observable
public final class ItemLinkRouter {
    /// The commands the links package adds.
    ///
    /// The app lists them with every package's commands.
    public static let commands: [BrowserCommand] = []

    /// The Marfa the app has open.
    ///
    /// The app sets it once it can answer for it. Until then a link says the person is not signed in.
    @ObservationIgnored public var context: (any ItemLinkContext)?

    /// Why the last link opened nothing, until the person has read it.
    public private(set) var refusal: ItemLinkRefusal?

    /// The first-launch offer to make this app the one that opens Marfa links.
    public let defaultOffer: DefaultLinkOffer

    /// The browser windows a link can open in.
    public let windows = LinkWindows()

    @ObservationIgnored private let navigation: NavigationHub
    @ObservationIgnored private let patience: Duration
    @ObservationIgnored private let interval: Duration
    @ObservationIgnored private var routing: Task<Void, Never>?
    @ObservationIgnored private var received = 0

    /// - Parameters:
    ///   - patience: How long a link waits for the copy to open before it says so. Marfa for Mac waited 30 seconds.
    ///   - interval: How often a waiting link asks the copy again.
    public init(
        navigation: NavigationHub, workspace: any LinkWorkspace = SystemLinkWorkspace(),
        defaults: UserDefaults = .standard, patience: Duration = .seconds(30), interval: Duration = .milliseconds(250)
    ) {
        self.navigation = navigation
        self.patience = patience
        self.interval = interval
        defaultOffer = DefaultLinkOffer(workspace: workspace, defaults: defaults)
    }

    /// Acts on `url` when it is a link to an item, and says whether it did.
    ///
    /// The app calls this for every URL it is asked to open. Anything that is not exactly an item's link, such as the
    /// sign-in's answer or a malformed `marfa://` link, is left alone and the answer is `false`.
    @discardableResult
    public func handle(_ url: URL) -> Bool {
        guard let link = ItemLink(url) else { return false }
        received += 1
        let number = received
        refusal = nil
        routing?.cancel()
        routing = Task { await route(link, number: number) }
        return true
    }

    /// Whether the refusal alert is up, which it is until the person has read it.
    ///
    /// The system sets it to `false` when the alert goes, by a button or by any other way, and that counts as read.
    var showsRefusal: Bool {
        get { refusal != nil }
        set { if !newValue { dismissRefusal() } }
    }

    /// Whether the first-launch offer is up: after any refusal has been read, and until the person has answered.
    ///
    /// The system sets it to `false` when the alert goes. Not Now has cleared the offer by then. Make Default clears it
    /// later, inside its `Task { await accept() }`, so the setter clears it first and the task still makes the default.
    /// An alert that went without an answer counts as Not Now.
    var showsOffer: Bool {
        get { refusal == nil && defaultOffer.pending != nil }
        set { if !newValue && refusal == nil { defaultOffer.decline() } }
    }

    /// Clears the refusal once the person has read it.
    public func dismissRefusal() {
        refusal = nil
    }

    private func route(_ link: ItemLink, number: Int) async {
        let clock = ContinuousClock()
        let deadline = clock.now + patience
        while received == number, !Task.isCancelled {
            let decision = await decide(link)
            guard received == number, !Task.isCancelled else { return }
            switch decision {
            case .open:
                navigation.open(link.itemID)
                return
            case .refuse(let reason):
                refusal = reason
                return
            case .wait:
                guard clock.now < deadline else {
                    refusal = .stillOpening
                    return
                }
                try? await clock.sleep(for: interval)
            }
        }
    }

    private func decide(_ link: ItemLink) async -> ItemLinkRoute {
        let standing = context?.standing
        if let route = ItemLinkRoute.decide(link, standing: standing) { return route }
        guard let context else { return .refuse(.notSignedIn) }
        return ItemLinkRoute.decide(held: await context.holding(link.itemID))
    }
}
