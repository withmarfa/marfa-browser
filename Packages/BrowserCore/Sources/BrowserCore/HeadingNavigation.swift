import Observation
import SwiftUI

/// An editor that can go to a heading of the text it shows.
@MainActor
public protocol HeadingNavigating: AnyObject {
    /// The item whose text the editor shows.
    var itemID: String { get }
    /// Scrolls the heading at `index` among the text's headings to the top and puts the caret at its start.
    ///
    /// When the heading there reads other than `text`, as after an edit, it goes to the first heading that reads
    /// `text`, and when none does, nowhere.
    func goToHeading(at index: Int, text: String)
}

/// The editor an item page's outline goes to headings in: the one that shows, or none.
///
/// An editor registers as its text appears and removes itself as it goes.
@MainActor
@Observable
public final class OutlineTarget {
    private var editor: (any HeadingNavigating)?

    public init() {}

    /// Makes `editor` the one the outline goes to headings in.
    public func show(_ editor: any HeadingNavigating) {
        self.editor = editor
    }

    /// Takes `editor` away, unless another has taken its place since.
    public func remove(_ editor: any HeadingNavigating) {
        if self.editor === editor { self.editor = nil }
    }

    /// The editor that shows the text of `itemID`, or `nil` when none does, so the outline never acts on another item.
    public func editor(for itemID: String) -> (any HeadingNavigating)? {
        guard let editor, editor.itemID == itemID else { return nil }
        return editor
    }
}

extension EnvironmentValues {
    /// The editor an item page's outline goes to headings in.
    @Entry public var outlineTarget: OutlineTarget?
}
