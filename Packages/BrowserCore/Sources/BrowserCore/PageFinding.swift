import Observation
import SwiftUI

/// A page that can find text in what it shows, such as the editor's note or a PDF.
///
/// Edit > Find, Find Next and Find Previous act on the page a window's `FindTarget` holds.
@MainActor
public protocol PageFinding: AnyObject {
    /// Shows the page's find bar and gives its field the keyboard.
    func showFind()
    /// Selects the next match, showing the find bar first when it has no words to find.
    func findNext()
    /// Selects the previous match, showing the find bar first when it has no words to find.
    func findPrevious()
}

/// The page a window's find commands act on: the one that shows, or none, which dims the commands.
///
/// A page that can find registers as it appears and removes itself as it goes.
@MainActor
@Observable
public final class FindTarget {
    public private(set) var page: (any PageFinding)?

    public init() {}

    /// Makes `page` the one the find commands act on.
    public func show(_ page: any PageFinding) {
        self.page = page
    }

    /// Takes `page` away, unless another page has taken its place since.
    public func remove(_ page: any PageFinding) {
        if self.page === page { self.page = nil }
    }
}

/// Holds a page's search until the find bar's words have stayed the same for `pause`, so a search for "t" never runs
/// ahead of the "tram" typed after it.
@MainActor
public final class FindTyping {
    /// How long the words must stay the same before the page searches them.
    public static let pause: Duration = .milliseconds(200)
    private var waiting: Task<Void, Never>?

    public init() {}

    /// Runs `search` after the pause, in place of the search still waiting.
    public func searchAfterPause(_ search: @escaping @MainActor () -> Void) {
        waiting?.cancel()
        waiting = Task {
            try? await Task.sleep(for: Self.pause)
            guard !Task.isCancelled else { return }
            search()
        }
    }

    /// Drops the search still waiting, as when the words are searched at once or find closes.
    public func cancel() {
        waiting?.cancel()
        waiting = nil
    }
}

extension EnvironmentValues {
    /// The find commands' target for the window a view is in.
    @Entry public var findTarget: FindTarget?
}
