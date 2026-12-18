import BrowserCore
import Foundation

/// The start of an item's text as a card's sheet draws it: its headings, paragraphs and list items, with the Markdown,
/// links and hashes taken out and its line breaks kept.
///
/// It reads only the start of the text, so a long text costs no more than a short one. The text is never written back.
enum CardText {
    /// The most of the text read, in characters.
    static let readLimit = 3_000
    /// The most characters the blocks hold, more than the largest card's sheet shows.
    static let shownLimit = 1_200
    /// The most blocks.
    static let blockLimit = 24

    static func blocks(of text: String) -> [CardBlock] {
        var reader = Reader()
        let end = text.index(text.startIndex, offsetBy: readLimit, limitedBy: text.endIndex) ?? text.endIndex
        var lines = text[..<end].split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        // A line cut part way by the read limit would end on half a word.
        if end < text.endIndex, lines.count > 1 { lines.removeLast() }
        for line in lines {
            reader.read(line)
            if reader.isFull { break }
        }
        reader.endParagraph()
        return reader.blocks
    }

    private struct Reader {
        var blocks: [CardBlock] = []
        private var paragraph: [String] = []
        private var fence: Substring?
        private var shown = 0

        var isFull: Bool { blocks.count >= CardText.blockLimit || shown >= CardText.shownLimit }

        mutating func read(_ line: Substring) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let marker = Self.fenceMarker(trimmed) {
                endParagraph()
                if let fence, marker.hasPrefix(fence) { self.fence = nil } else if fence == nil { fence = marker }
                return
            }
            if fence != nil {
                if !trimmed.isEmpty { paragraph.append(trimmed) }
                return
            }
            if Self.isTableRule(trimmed) { return }
            if trimmed.isEmpty || Self.isBreak(trimmed) || trimmed.hasPrefix("<!--") {
                endParagraph()
                return
            }
            let quoted = Self.unquoted(trimmed)
            if let heading = quoted.firstMatch(of: #/^#{1,6}[ \t]+(.*?)[ \t#]*$/#) {
                add(.heading, Self.inline(heading.1))
            } else if quoted.wholeMatch(of: #/=+/#) != nil, !paragraph.isEmpty {
                let lines = paragraph
                paragraph = []
                add(.heading, lines.joined(separator: "\n"))
            } else if let item = quoted.firstMatch(of: #/^(?:[-*+]|\d{1,9}[.)])[ \t]+(?:\[[ xX]\][ \t]+)?(.*)$/#) {
                add(.listItem, Self.inline(item.1))
            } else if quoted.hasPrefix("|") {
                let cells = quoted.split(separator: "|").map { Self.inline($0) }.filter { !$0.isEmpty }
                if !cells.isEmpty { paragraph.append(cells.joined(separator: "  ")) }
            } else {
                let words = Self.inline(quoted)
                if !words.isEmpty { paragraph.append(words) }
            }
        }

        mutating func endParagraph() {
            guard !paragraph.isEmpty else { return }
            let lines = paragraph
            paragraph = []
            add(.paragraph, lines.joined(separator: "\n"))
        }

        private mutating func add(_ kind: CardBlock.Kind, _ text: String) {
            endParagraph()
            guard !text.isEmpty, !isFull else { return }
            blocks.append(CardBlock(kind, text))
            shown += text.count
        }

        private static func fenceMarker(_ line: String) -> Substring? {
            line.firstMatch(of: #/^(?:`{3,}|~{3,})/#)?.output
        }

        private static func isBreak(_ line: String) -> Bool {
            line.wholeMatch(of: #/(?:\*[ \t]*){3,}|(?:-[ \t]*){3,}|(?:_[ \t]*){3,}/#) != nil
        }

        private static func isTableRule(_ line: String) -> Bool {
            let rule = #/\|?(?:[ \t]*:?-+:?[ \t]*\|)*[ \t]*:?-+:?[ \t]*\|?/#
            return line.contains("|") && line.contains("-") && line.wholeMatch(of: rule) != nil
        }

        private static func unquoted(_ line: String) -> String {
            var line = Substring(line)
            while line.hasPrefix(">") { line = line.dropFirst().drop { $0 == " " || $0 == "\t" } }
            return String(line)
        }

        /// Where an escaped mark waits, in a private use plane, while the patterns run.
        private static let setAside: UInt32 = 0xF0000

        /// The words of one line, with its inline Markdown, links, pictures, tags' hashes and markup taken out.
        static func inline(_ line: some StringProtocol) -> String {
            // An escaped mark is set aside first, so that no pattern below reads it as markup.
            var text = String(line).replacing(#/\\([\\`*_{}\[\]()#+\-.!>|~=<])/#) { match in
                match.1.unicodeScalars.first.flatMap { Unicode.Scalar(Self.setAside + $0.value) }.map(String.init) ?? ""
            }
            text.replace(#/!\[[^\]]*\]\([^)]*\)/#, with: "")
            text.replace(#/\[\[([^\]|]+)\|([^\]]+)\]\]/#) { $0.2 }
            text.replace(#/\[\[([^\]]+)\]\]/#) { $0.1 }
            text.replace(#/\[\^[^\]]+\]/#, with: "")
            text.replace(#/\[([^\]]+)\]\([^)]*\)/#) { $0.1 }
            text.replace(#/\[([^\]]+)\]\[[^\]]*\]/#) { $0.1 }
            text.replace(#/<(?:https?|mailto):[^>]*>/#, with: "")
            text.replace(#/https?:\/\/\S+/#, with: "")
            text.replace(#/<\/?[A-Za-z][^>]*>/#, with: "")
            text.replace(#/`+([^`]+)`+/#) { $0.1 }
            text.replace(#/\*\*(.+?)\*\*/#) { $0.1 }
            text.replace(#/__(.+?)__/#) { $0.1 }
            text.replace(#/~~(.+?)~~/#) { $0.1 }
            text.replace(#/==(.+?)==/#) { $0.1 }
            text.replace(#/\*([^*\s][^*]*?)\*/#) { $0.1 }
            text.replace(#/\b_([^_\s][^_]*?)_\b/#) { $0.1 }
            text.replace(#/(^|\s)#([\p{L}\p{N}_])/#) { "\($0.1)\($0.2)" }
            text.replace(#/[ \t]+/#, with: " ")
            text = String(
                String.UnicodeScalarView(
                    text.unicodeScalars.map { scalar in
                        (Self.setAside..<Self.setAside + 0x80).contains(scalar.value)
                            ? Unicode.Scalar(scalar.value - Self.setAside) ?? scalar : scalar
                    }))
            return text.trimmingCharacters(in: .whitespaces)
        }
    }
}
