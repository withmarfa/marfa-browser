import BrowserCore
import Foundation
import Observation

/// Reads the file an item holds, for the viewers.
///
/// The data layer gives a copy at a temporary location. The copy is this page's own, so it is removed when the page
/// is done with it.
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
    func load(_ itemID: String, from files: (any ItemFileAccess)?) async {
        guard let files else {
            state = .none
            return
        }
        do {
            if let url = try await files.fileCopy(of: itemID) {
                state = .ready(url)
            } else {
                state = .none
            }
        } catch {
            state = .failed
        }
    }

    /// Removes the copy this page asked for.
    func discard() {
        if case .ready(let url) = state { try? FileManager.default.removeItem(at: url) }
        state = .loading
    }
}
