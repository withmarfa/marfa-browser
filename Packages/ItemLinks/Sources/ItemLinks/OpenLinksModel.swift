import Foundation
import Observation

/// The apps that open a `marfa://` link on this Mac, and the one macOS holds as the default.
///
/// macOS keeps the default. This stores nothing and reads it back after every change, so the pop-up shows what macOS
/// holds and never only what was chosen.
@MainActor @Observable
public final class OpenLinksModel {
    /// What a refused change leaves for the row to say.
    public struct Refusal: Equatable, Sendable {
        /// The app macOS kept, if it names one.
        public let keptTitle: String?
    }

    public private(set) var apps: [LinkApp] = []
    public private(set) var current: URL?
    public private(set) var isChanging = false
    /// Set when a change was refused or failed, until the next read.
    public private(set) var refusal: Refusal?

    @ObservationIgnored private let workspace: any LinkWorkspace

    public init(workspace: any LinkWorkspace = SystemLinkWorkspace()) {
        self.workspace = workspace
    }

    /// Reads the list and the default again.
    ///
    /// The settings pane does it when it appears and when the app becomes active, since another app can register or take
    /// the scheme at any time.
    public func refresh() {
        refusal = nil
        read()
    }

    /// Asks macOS to make `url` the default, then shows what macOS now holds.
    public func choose(_ url: URL) async {
        guard url != current, !isChanging else { return }
        isChanging = true
        refusal = nil
        var failed = false
        do {
            try await workspace.setDefault(url)
        } catch {
            failed = true
        }
        read()
        // Declining macOS's question is not an error to the call, so the read-back decides.
        if failed || current != url {
            refusal = Refusal(keptTitle: apps.first { $0.url == current }?.title)
        }
        isChanging = false
    }

    private func read() {
        var urls = workspace.appsOpeningLinks()
        let defaultApp = workspace.defaultApp()
        // The default is listed even where macOS leaves it out of the registered apps, so the pop-up never shows a blank.
        if let defaultApp, !urls.contains(defaultApp) { urls.append(defaultApp) }
        let candidates = urls.map(workspace.candidate(for:))
        let titles = LinkApp.titles(for: candidates)
        apps = zip(candidates, titles).map { LinkApp(url: $0.url, name: $0.name, title: $1) }
        current = defaultApp
    }
}
