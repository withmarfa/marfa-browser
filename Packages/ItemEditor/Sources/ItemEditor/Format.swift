import SwiftUI

/// A formatting command the formatting bar offers and the page carries out.
enum Format: CaseIterable, Hashable, Sendable {
    case body, title, heading, subheading
    case bold, italic, strikethrough, highlight, code, link
    case bulletList, orderedList, checklist
    case quote, codeBlock, table

    /// The styles the bar's style menu lists, in order.
    static let styles: [Format] = [.body, .title, .heading, .subheading]
    /// The buttons that follow the style menu, with a gap between each group.
    static let marks: [Format] = [.bold, .italic, .strikethrough, .highlight, .code, .link]
    static let lists: [Format] = [.bulletList, .orderedList, .checklist]
    static let blocks: [Format] = [.quote, .codeBlock, .table]

    var title: String {
        switch self {
        case .body: Words.formatBody.string
        case .title: Words.formatTitle.string
        case .heading: Words.formatHeading.string
        case .subheading: Words.formatSubheading.string
        case .bold: Words.formatBold.string
        case .italic: Words.formatItalic.string
        case .strikethrough: Words.formatStrikethrough.string
        case .highlight: Words.formatHighlight.string
        case .code: Words.formatCode.string
        case .link: Words.formatLink.string
        case .bulletList: Words.formatBulletList.string
        case .orderedList: Words.formatOrderedList.string
        case .checklist: Words.formatChecklist.string
        case .quote: Words.formatQuote.string
        case .codeBlock: Words.formatCodeBlock.string
        case .table: Words.formatTable.string
        }
    }

    /// The page's name for the command, and its argument.
    var command: (name: String, argument: String?) {
        switch self {
        case .body: ("paragraph", nil)
        case .title: ("heading", "1")
        case .heading: ("heading", "2")
        case .subheading: ("heading", "3")
        case .bold: ("bold", nil)
        case .italic: ("italic", nil)
        case .strikethrough: ("strikethrough", nil)
        case .highlight: ("highlight", nil)
        case .code: ("code", nil)
        case .link: ("link", nil)
        case .bulletList: ("bulletList", nil)
        case .orderedList: ("orderedList", nil)
        case .checklist: ("taskList", nil)
        case .quote: ("quote", nil)
        case .codeBlock: ("codeBlock", nil)
        case .table: ("table", nil)
        }
    }

    /// Whether the command's style is what the caret sits in.
    func isActive(in caret: CaretState) -> Bool {
        switch self {
        case .body: caret.block == .paragraph
        case .title: caret.block == .heading(1)
        case .heading: caret.block == .heading(2)
        case .subheading: caret.block == .heading(3)
        case .bold: caret.marks.contains("bold")
        case .italic: caret.marks.contains("italic")
        case .strikethrough: caret.marks.contains("strikethrough")
        case .highlight: caret.marks.contains("highlight")
        case .code: caret.marks.contains("code")
        case .link: caret.marks.contains("link")
        case .bulletList: caret.block == .bulletList
        case .orderedList: caret.block == .orderedList
        case .checklist: caret.block == .taskList
        case .quote: caret.quoted
        case .codeBlock: caret.block == .codeBlock
        case .table: caret.inTable
        }
    }

    /// Whether the page can run the command where the caret is.
    ///
    /// A command the page does not report can run.
    func isEnabled(in caret: CaretState) -> Bool {
        if self == .table { return !caret.inTable }
        return caret.formats[command.name == "heading" ? "heading\(command.argument ?? "")" : command.name] ?? true
    }
}
