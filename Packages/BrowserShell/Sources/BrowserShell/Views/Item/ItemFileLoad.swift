import BrowserCore
import Foundation
import Observation

/// Reads the file an item holds, for the viewers.
///
/// The data layer gives a copy at a temporary location, in a folder no other caller shares. The copy is this page's
/// own, so it is removed when the page is done with it.
@MainActor
@Observable
final class ItemFileLoad {
    enum State: Equatable {
        case loading
        /// The copy of the file.
        case ready(URL)
        /// The item holds no file.
        case none
        case failed
    }

    private(set) var state: State = .loading

    /// Asks for the file of `itemID`, and `.none` when `files` is `nil`.
    ///
    /// A copy that arrives after this call was cancelled is removed and sets nothing: the page has moved on.
    func load(_ itemID: String, from files: (any ItemFileAccess)?) async {
        guard let files else {
            state = .none
            return
        }
        do {
            let url = try await files.fileCopy(of: itemID)
            if Task.isCancelled {
                if let url { Self.remove(url) }
                return
            }
            state = url.map { .ready($0) } ?? .none
        } catch {
            if !Task.isCancelled { state = .failed }
        }
    }

    /// Removes the copy this page asked for.
    func discard() {
        if case .ready(let url) = state { Self.remove(url) }
        state = .loading
    }

    /// Removes a copy and the folder it was made in, which no one else shares.
    private static func remove(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
        let folder = url.deletingLastPathComponent()
        if (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.isEmpty == true {
            try? FileManager.default.removeItem(at: folder)
        }
    }
}
