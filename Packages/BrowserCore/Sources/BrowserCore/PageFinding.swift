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

extension EnvironmentValues {
    /// The find commands' target for the window a view is in.
    @Entry public var findTarget: FindTarget?
}
