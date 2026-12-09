import Foundation

/// The words of the item page's panel, its properties and its conversation and transcript pages, in their own table so
/// the page's words stay apart from the shell's.
extension ItemWords {
    static var size: String { String(localized: "Size", table: "ItemPage", bundle: .module) }
    static var pages: String { String(localized: "Pages", table: "ItemPage", bundle: .module) }
    static var dimensions: String { String(localized: "Dimensions", table: "ItemPage", bundle: .module) }
    static var length: String { String(localized: "Length", table: "ItemPage", bundle: .module) }
    static var transcript: String { String(localized: "Transcript", table: "ItemPage", bundle: .module) }
    static var low: String { String(localized: "Low", table: "ItemPage", bundle: .module) }
    static var medium: String { String(localized: "Medium", table: "ItemPage", bundle: .module) }
    static var high: String { String(localized: "High", table: "ItemPage", bundle: .module) }
    static var urgent: String { String(localized: "Urgent", table: "ItemPage", bundle: .module) }
    static var showMoreMessages: String { String(localized: "Show More Messages", table: "ItemPage", bundle: .module) }
    static var noMessages: String { String(localized: "No messages yet", table: "ItemPage", bundle: .module) }
    static var noMessagesHint: String {
        String(localized: "This conversation has no messages on this Mac yet.", table: "ItemPage", bundle: .module)
    }
    static var cantReadMessages: String {
        String(localized: "Can’t read the messages", table: "ItemPage", bundle: .module)
    }
    static var cantReadMessagesHint: String {
        String(
            localized: "Marfa Browser can’t read this conversation’s messages right now.", table: "ItemPage",
            bundle: .module)
    }
    static var readingMessages: String {
        String(localized: "Reading the messages…", table: "ItemPage", bundle: .module)
    }

    /// `today at 09:14`, inside a sentence such as "Edited today at 09:14".
    static func todayAt(_ time: String) -> String {
        String(localized: "today at \(time)", table: "ItemPage", bundle: .module)
    }

    /// `yesterday at 18:52`, inside a sentence.
    static func yesterdayAt(_ time: String) -> String {
        String(localized: "yesterday at \(time)", table: "ItemPage", bundle: .module)
    }

    /// `on 2 December at 15:02`, inside a sentence.
    static func onDayAt(_ day: String, _ time: String) -> String {
        String(localized: "on \(day) at \(time)", table: "ItemPage", bundle: .module)
    }

    /// A picture's size in pixels, such as `4032 × 3024`.
    static func dimensions(width: Int, height: Int) -> String {
        String(localized: "\(width) × \(height)", table: "ItemPage", bundle: .module)
    }
}
