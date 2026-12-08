import BrowserCore
import BrowserDesign
import Foundation
import Marfa
import SwiftUI

/// What an item's heading shows under its title: the line that says when the item was edited, saved or recorded, and
/// a bookmark's link under it.
///
/// The shell chooses it from the item's kind and row and gives it to the editor, which cannot read the row, so the
/// line follows the row's times as a save moves them.
struct ItemHeadingChoice: Equatable {
    /// Which time the line gives.
    enum Line: Equatable {
        /// When the item's text or properties last changed: a note, a task, a person or a conversation.
        case edited(Date)
        /// When a bookmark was saved to the Marfa.
        case saved(Date)
        /// When a recording was made.
        case recorded(Date)
    }

    var line: Line?
    /// The address a bookmark saves, when it is a web address.
    var link: URL?

    /// The choice for an item of the type `lineage` names, which is the type and those above it, with the
    /// `properties` the page has read of it.
    static func of(_ row: ItemRow, lineage: [String], kind: ItemPageKind, properties: JSONObject) -> ItemHeadingChoice {
        if kind == .audio { return ItemHeadingChoice(line: .recorded(row.occurred)) }
        if lineage.contains("core.bookmark") {
            return ItemHeadingChoice(line: .saved(row.created), link: webAddress(properties["url"]?.string))
        }
        return ItemHeadingChoice(line: .edited(row.updated))
    }

    /// The line's words, such as "Edited today at 09:14".
    func lineText(now: Date = .now, calendar: Calendar = .current, locale: Locale = .current) -> String? {
        func when(_ date: Date) -> String { ShellDates.inSentence(date, now: now, calendar: calendar, locale: locale) }
        return line.map { line in
            switch line {
            case .edited(let date): String(localized: DesignWords.edited(when(date)))
            case .saved(let date): String(localized: DesignWords.saved(when(date)))
            case .recorded(let date): String(localized: DesignWords.recorded(when(date)))
            }
        }
    }

    /// What the editor shows under the title.
    ///
    /// - Parameter titleCaret: Where the title takes the keyboard as the page first shows, for an item just added.
    func lines(titleCaret: Range<Int>? = nil) -> ItemHeadingLines {
        ItemHeadingLines(
            line: lineText(), link: link.map { ItemHeadingLines.Link(url: $0, shown: Self.shown($0)) },
            titleCaret: titleCaret)
    }

    /// `text` as a web address, or `nil` when there is none or it is not an `http` or `https` address.
    static func webAddress(_ text: String?) -> URL? {
        guard let text, let url = URL(string: text.trimmingCharacters(in: .whitespaces)),
            let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), url.host() != nil
        else { return nil }
        return url
    }

    /// An address as the heading shows it: without its scheme, a leading `www.` or a closing `/`, such as
    /// `carris.pt/en/tram-28`.
    static func shown(_ url: URL) -> String {
        var text = url.absoluteString
        if let range = text.range(of: "://") { text = String(text[range.upperBound...]) }
        if text.lowercased().hasPrefix("www.") { text = String(text.dropFirst(4)) }
        if text.hasSuffix("/") { text = String(text.dropLast()) }
        return text
    }
}
