import Foundation

/// An item a link can name, with the title to show for it.
public struct LinkedItem: Hashable, Sendable {
    public var id: String
    public var title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}

/// A `[[link]]` as the person wrote it.
public struct AuthoredLink: Hashable, Sendable {
    /// The link's text exactly as written, brackets included, such as `[[Plan\|Label]]` in a table cell.
    public var raw: String
    /// The text between the brackets that names the item, as the page read it.
    public var target: String
    /// The text the link stands in.
    ///
    /// That is the whole table when the link is in a table cell, where `\|` is the table's own bar, and otherwise its
    /// line. The core reads the link in it.
    public var context: String

    public init(raw: String, target: String, context: String? = nil) {
        self.raw = raw
        self.target = target
        self.context = context ?? raw
    }
}

/// What a link names.
public enum LinkAnswer: Hashable, Sendable {
    /// Exactly one item.
    case item(LinkedItem)
    /// More than one item answers to the name, so the person chooses.
    case choices([LinkedItem])
    /// No item answers to the name.
    case missing
}

/// Answers the editor's questions about links, so the editor never reaches the Marfa itself.
///
/// The app supplies one that reads the working copy. The editor asks it which titles to offer after `[[`, and what the
/// links in an item name where they stand.
public protocol ItemLinkSource: Sendable {
    /// The titles that answer what the person has typed after `[[` in item `itemID`, best first. Each is one the link
    /// `[[title]]` names that item alone by.
    func titles(matching query: String, in itemID: String) async -> [String]

    /// What each of `links` names, where it stands in item `itemID`, in the order asked.
    ///
    /// The answer to a link the source cannot read is ``LinkAnswer/choices(_:)`` with no items, so the editor assumes
    /// nothing about it.
    func answers(for links: [AuthoredLink], in itemID: String) async -> [LinkAnswer]
}

extension ItemLinkSource {
    /// What `link` names, where it stands in item `itemID`.
    public func answer(for link: AuthoredLink, in itemID: String) async -> LinkAnswer {
        await answers(for: [link], in: itemID).first ?? .choices([])
    }
}

/// A source that knows no items, for an editor shown with no link lookup.
public struct NoLinks: ItemLinkSource {
    public init() {}

    public func titles(matching query: String, in itemID: String) async -> [String] { [] }

    public func answers(for links: [AuthoredLink], in itemID: String) async -> [LinkAnswer] {
        links.map { _ in .choices([]) }
    }
}
