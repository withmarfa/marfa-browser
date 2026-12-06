import AppKit
import Foundation

/// What the system says about the apps that open `marfa://` links, and the one thing it lets the app change.
///
/// A fake stands in for it in tests.
@MainActor
public protocol LinkWorkspace: AnyObject {
    /// This app's location, which a default app is compared with.
    var ownApp: URL { get }
    /// The apps registered for `marfa://` links.
    func appsOpeningLinks() -> [URL]
    /// The app macOS opens `marfa://` links in, if it names one.
    func defaultApp() -> URL?
    /// Asks macOS to open `marfa://` links in `app`.
    ///
    /// macOS may ask the person first, and declining is not an error, so a caller reads the default back afterwards.
    func setDefault(_ app: URL) async throws
    /// How the app is called and where it sits, to tell two builds of one app apart.
    func candidate(for app: URL) -> LinkApp.Candidate
}

/// The Mac's own workspace.
@MainActor
public final class SystemLinkWorkspace: LinkWorkspace {
    static let scheme = "marfa"
    /// Only the scheme matters to the system's answer.
    private static let sample = URL(string: "\(scheme)://instance/item")

    public init() {}

    public var ownApp: URL { Bundle.main.bundleURL }

    public func appsOpeningLinks() -> [URL] {
        guard let sample = Self.sample else { return [] }
        return NSWorkspace.shared.urlsForApplications(toOpen: sample)
    }

    public func defaultApp() -> URL? {
        Self.sample.flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) }
    }

    public func setDefault(_ app: URL) async throws {
        try await NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: Self.scheme)
    }

    public func candidate(for app: URL) -> LinkApp.Candidate {
        let manager = FileManager.default
        var name = manager.displayName(atPath: app.path)
        if name.hasSuffix(".app") { name.removeLast(4) }
        let folder = app.deletingLastPathComponent()
        return LinkApp.Candidate(
            url: app, name: name,
            version: Bundle(url: app)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            folder: manager.displayName(atPath: folder.path),
            path: (folder.path as NSString).abbreviatingWithTildeInPath)
    }
}

/// One app that registered `marfa://`, as the pop-up lists it.
public struct LinkApp: Identifiable, Equatable, Sendable {
    public let url: URL
    /// What the app is called.
    public let name: String
    /// What the pop-up lists: the name, with the version and folder when another app shares the name.
    public let title: String
    public var id: URL { url }

    /// What the naming of a group of apps needs of one: how it is called and where it sits.
    public struct Candidate: Equatable, Sendable {
        public let url: URL
        public let name: String
        public let version: String?
        /// The folder's name, as Finder shows it.
        public let folder: String
        /// The folder's path, for two builds whose folders share a name.
        public let path: String

        public init(url: URL, name: String, version: String?, folder: String, path: String) {
            self.url = url
            self.name = name
            self.version = version
            self.folder = folder
            self.path = path
        }
    }

    /// The menu's titles, in order.
    ///
    /// An app whose name no other shares keeps its name. Apps that share one are told apart by version and folder, and by
    /// the folder's whole path where those match too.
    static func titles(for candidates: [Candidate]) -> [String] {
        let sharing = Dictionary(grouping: candidates, by: \.name)
        return candidates.map { candidate in
            let group = sharing[candidate.name] ?? []
            guard group.count > 1 else { return candidate.name }
            let sameFolder = group.filter { $0.folder == candidate.folder && $0.version == candidate.version }
            let place = sameFolder.count > 1 ? candidate.path : candidate.folder
            guard let version = candidate.version else { return Words.appInFolder(name: candidate.name, folder: place) }
            return Words.appVersionInFolder(name: candidate.name, version: version, folder: place)
        }
    }
}
