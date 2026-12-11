import Observation
import SwiftUI

/// An editor that can go to a heading of the text it shows.
@MainActor
public protocol HeadingNavigating: AnyObject {
    /// The item whose text the editor shows.
    var itemID: String { get }
    /// The headings of the text as the editor reads them, and the one in view.
    var outline: PageOutline { get }
    /// Scrolls the heading at `index` of `outline` to the top and puts the caret at its start.
    ///
    /// When the heading there reads other than `text`, as after an edit the outline has not caught up with yet, it goes
    /// to the first heading that reads `text`, and when none does, nowhere.
    func goToHeading(at index: Int, text: String)
}

/// The headings of the text an editor shows, as its page reads them, and the one at the top of its view.
@MainActor
@Observable
public final class PageOutline {
    /// The headings in order, at most `MarkdownHeadings.most`, or `nil` while the editor cannot go to one: before its
    /// page has read the text, and once it takes no more input.
    public var headings: [MarkdownHeading]?
    /// The index in `headings` of the heading at the top of the view, or `nil` when none is.
    public var current: Int?

    public init() {}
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
