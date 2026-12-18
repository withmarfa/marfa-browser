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

    /// `patterns` is made once for a batch of texts: a pattern compiles on its first use.
    static func blocks(of text: String, patterns: Patterns = Patterns()) -> [CardBlock] {
        var reader = Reader(patterns: patterns)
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

    /// The patterns that find the Markdown in a line, each run only on a line that holds the mark it looks for.
    ///
    /// A `Regex` is not `Sendable`, so each batch makes its own.
    struct Patterns {
        fileprivate let listItem = #/^(?:[-*+]|\d{1,9}[.)])[ \t]+(?:\[[ xX]\][ \t]+)?(.*)$/#
        fileprivate let tableRule = #/\|?(?:[ \t]*:?-+:?[ \t]*\|)*[ \t]*:?-+:?[ \t]*\|?/#
        fileprivate let picture = #/!\[[^\]]*\]\([^)]*\)/#
        fileprivate let namedWikiLink = #/\[\[([^\]|]+)\|([^\]]+)\]\]/#
        fileprivate let wikiLink = #/\[\[([^\]]+)\]\]/#
        fileprivate let footnote = #/\[\^[^\]]+\]/#
        fileprivate let link = #/\[([^\]]+)\]\([^)]*\)/#
        fileprivate let referenceLink = #/\[([^\]]+)\]\[[^\]]*\]/#
        fileprivate let autolink = #/<(?:https?|mailto):[^>]*>/#
        fileprivate let address = #/https?:\/\/\S+/#
        fileprivate let tag = #/<\/?[A-Za-z][^>]*>/#
        fileprivate let code = #/`+([^`]+)`+/#
        fileprivate let strong = #/\*\*(.+?)\*\*/#
        fileprivate let strongUnderscores = #/__(.+?)__/#
        fileprivate let struck = #/~~(.+?)~~/#
        fileprivate let marked = #/==(.+?)==/#
        fileprivate let emphasis = #/\*([^*\s][^*]*?)\*/#
        fileprivate let emphasisUnderscores = #/\b_([^_\s][^_]*?)_\b/#
        fileprivate let hashtag = #/(^|\s)#([\p{L}\p{N}_])/#

        init() {}
    }

    private struct Reader {
        let patterns: Patterns
        var blocks: [CardBlock] = []
        private var paragraph: [String] = []
        /// Whether the open paragraph is in a quote, where only a quoted line can underline it.
        private var paragraphIsQuoted = false
        private var fence: Substring?
        private var shown = 0

        init(patterns: Patterns) {
            self.patterns = patterns
        }

        var isFull: Bool { blocks.count >= CardText.blockLimit || shown >= CardText.shownLimit }

        mutating func read(_ line: Substring) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let marker = Self.fenceMarker(trimmed) {
                endParagraph()
                if let fence, marker.hasPrefix(fence) { self.fence = nil } else if fence == nil { fence = marker }
                return
            }
            if fence != nil {
                if !trimmed.isEmpty { append(trimmed, quoted: false) }
                return
            }
            if isTableRule(trimmed) { return }
            // A line of dashes under a paragraph underlines it as a heading, as a line of equals signs does.
            if !paragraph.isEmpty, !paragraphIsQuoted, Self.isAll(trimmed, "-") {
                underline()
                return
            }
            if trimmed.isEmpty || Self.isBreak(trimmed) || trimmed.hasPrefix("<!--") {
                endParagraph()
                return
            }
            let quoted = Self.unquoted(trimmed)
            let isQuoted = quoted.count != trimmed.count
            if let heading = Self.heading(quoted) {
                add(.heading, inline(heading))
            } else if !paragraph.isEmpty, paragraphIsQuoted == isQuoted,
                Self.isAll(quoted, "=") || Self.isAll(quoted, "-")
            {
                underline()
            } else if isQuoted, Self.isBreak(quoted) {
                endParagraph()
            } else if let first = quoted.first,
                first == "-" || first == "*" || first == "+" || ("0"..."9").contains(first),
                let item = quoted.firstMatch(of: patterns.listItem)
            {
                add(.listItem, inline(item.1))
            } else if quoted.hasPrefix("|") {
                let cells = quoted.split(separator: "|").map { inline($0) }.filter { !$0.isEmpty }
                if !cells.isEmpty { append(cells.joined(separator: "  "), quoted: isQuoted) }
            } else {
                let words = inline(quoted)
                if !words.isEmpty { append(words, quoted: isQuoted) }
            }
        }

        private mutating func append(_ line: String, quoted: Bool) {
            if paragraph.isEmpty { paragraphIsQuoted = quoted }
            paragraph.append(line)
        }

        mutating func endParagraph() {
            guard !paragraph.isEmpty else { return }
            let lines = paragraph
            paragraph = []
            add(.paragraph, lines.joined(separator: "\n"))
        }

        private mutating func underline() {
            let lines = paragraph
            paragraph = []
            add(.heading, lines.joined(separator: "\n"))
        }

        private mutating func add(_ kind: CardBlock.Kind, _ text: String) {
            endParagraph()
            guard !text.isEmpty, !isFull else { return }
            blocks.append(CardBlock(kind, text))
            shown += text.count
        }

        private static func fenceMarker(_ line: String) -> Substring? {
            guard let mark = line.first, mark == "`" || mark == "~" else { return nil }
            let marker = line.prefix { $0 == mark }
            return marker.count >= 3 ? marker : nil
        }

        private static func isAll(_ line: String, _ mark: Character) -> Bool {
            !line.isEmpty && line.allSatisfy { $0 == mark }
        }

        /// A thematic break: three or more of one of `*`, `-` and `_`, with spaces or tabs between them.
        private static func isBreak(_ line: String) -> Bool {
            guard let mark = line.first, mark == "*" || mark == "-" || mark == "_" else { return false }
            var count = 0
            for character in line {
                if character == mark {
                    count += 1
                } else if character != " " && character != "\t" {
                    return false
                }
            }
            return count >= 3
        }

        private func isTableRule(_ line: String) -> Bool {
            line.contains("|") && line.contains("-") && line.wholeMatch(of: patterns.tableRule) != nil
        }

        /// The words of an ATX heading, `## Words ##`, with its closing hashes and spaces taken off.
        private static func heading(_ line: String) -> Substring? {
            let hashes = line.prefix { $0 == "#" }.count
            guard (1...6).contains(hashes) else { return nil }
            let rest = line.dropFirst(hashes)
            guard let space = rest.first, space == " " || space == "\t" else { return nil }
            var words = rest.drop { $0 == " " || $0 == "\t" }
            while let last = words.last, last == " " || last == "\t" || last == "#" { words = words.dropLast() }
            return words
        }

        private static func unquoted(_ line: String) -> String {
            var line = Substring(line)
            while line.hasPrefix(">") { line = line.dropFirst().drop { $0 == " " || $0 == "\t" } }
            return String(line)
        }

        /// Where an escaped mark waits, in a private use plane, while the patterns run.
        private static let setAside: UInt32 = 0xF0000
        private static let escapable = Set("\\`*_{}[]()#+-.!>|~=<")

        /// The words of one line, with its inline Markdown, links, pictures, tags' hashes and markup taken out.
        func inline(_ line: some StringProtocol) -> String {
            // An escaped mark is set aside first, so that no pattern below reads it as markup.
            var text = String(line)
            let escaped = text.utf8.contains(UInt8(ascii: "\\"))
            if escaped { text = Self.setAsideEscapes(text) }
            // A pattern only takes marks out, so the marks the line holds now are all any later pattern can find.
            let marks = Marks(text)
            if marks.has("!", "[") { text.replace(patterns.picture, with: "") }
            if marks.has("[", "]") {
                text.replace(patterns.namedWikiLink) { $0.2 }
                text.replace(patterns.wikiLink) { $0.1 }
                if marks.has("^") { text.replace(patterns.footnote, with: "") }
                text.replace(patterns.link) { $0.1 }
                text.replace(patterns.referenceLink) { $0.1 }
            }
            if marks.has("<", ">") { text.replace(patterns.autolink, with: "") }
            if marks.has(":", "/") { text.replace(patterns.address, with: "") }
            if marks.has("<", ">") { text.replace(patterns.tag, with: "") }
            if marks.has("`") { text.replace(patterns.code) { $0.1 } }
            if marks.has("*") { text.replace(patterns.strong) { $0.1 } }
            if marks.has("_") { text.replace(patterns.strongUnderscores) { $0.1 } }
            if marks.has("~") { text.replace(patterns.struck) { $0.1 } }
            if marks.has("=") { text.replace(patterns.marked) { $0.1 } }
            if marks.has("*") { text.replace(patterns.emphasis) { $0.1 } }
            if marks.has("_") { text.replace(patterns.emphasisUnderscores) { $0.1 } }
            if marks.has("#") { text.replace(patterns.hashtag) { "\($0.1)\($0.2)" } }
            if marks.has("&", ";") { text = Self.withReferencesRead(text) }
            text = Self.oneSpaceApart(text)
            if escaped { text = Self.putBackEscapes(text) }
            return text.trimmingCharacters(in: .whitespaces)
        }

        private static func setAsideEscapes(_ text: String) -> String {
            var result = String.UnicodeScalarView()
            var scalars = text.unicodeScalars.makeIterator()
            while let scalar = scalars.next() {
                guard scalar == "\\" else {
                    result.append(scalar)
                    continue
                }
                guard let next = scalars.next() else {
                    result.append(scalar)
                    break
                }
                if escapable.contains(Character(next)), let kept = Unicode.Scalar(setAside + next.value) {
                    result.append(kept)
                } else {
                    // A backslash before anything else is kept as written.
                    result.append(scalar)
                    result.append(next)
                }
            }
            return String(result)
        }

        private static func putBackEscapes(_ text: String) -> String {
            String(
                String.UnicodeScalarView(
                    text.unicodeScalars.map { scalar in
                        (setAside..<setAside + 0x80).contains(scalar.value)
                            ? Unicode.Scalar(scalar.value - setAside) ?? scalar : scalar
                    }))
        }

        private static let namedReferences: [String: Unicode.Scalar] = [
            "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
        ]

        /// The line with each character reference, such as `&#x20;`, `&#38;` or `&amp;`, read as the character it names.
        ///
        /// A reference to no character, or a name this list does not hold, is kept as written.
        private static func withReferencesRead(_ text: String) -> String {
            let scalars = Array(text.unicodeScalars)
            var result = String.UnicodeScalarView()
            var index = 0
            while index < scalars.count {
                guard scalars[index] == "&",
                    let end = scalars[(index + 1)...].prefix(10).firstIndex(of: ";"),
                    let named = reference(String(String.UnicodeScalarView(scalars[(index + 1)..<end])))
                else {
                    result.append(scalars[index])
                    index += 1
                    continue
                }
                result.append(named)
                index = end + 1
            }
            return String(result)
        }

        private static func reference(_ body: String) -> Unicode.Scalar? {
            guard body.hasPrefix("#") else { return namedReferences[body] }
            let digits = body.dropFirst()
            let value =
                digits.first == "x" || digits.first == "X"
                ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits, radix: 10)
            guard let value, value != 0 else { return nil }
            return Unicode.Scalar(value)
        }

        /// The line with each run of spaces and tabs made one space.
        private static func oneSpaceApart(_ text: String) -> String {
            var previous: UInt8 = 0
            let hasRun = text.utf8.contains { byte in
                defer { previous = byte }
                return byte == UInt8(ascii: "\t") || (byte == UInt8(ascii: " ") && previous == UInt8(ascii: " "))
            }
            guard hasRun else { return text }
            var result = ""
            result.reserveCapacity(text.utf8.count)
            var inRun = false
            for character in text {
                if character == " " || character == "\t" {
                    if !inRun { result.append(" ") }
                    inRun = true
                } else {
                    result.append(character)
                    inRun = false
                }
            }
            return result
        }
    }
}

/// The ASCII marks a line holds, found in one pass, so that a pattern runs only on a line that holds its marks.
private struct Marks {
    private var low: UInt64 = 0
    private var high: UInt64 = 0

    init(_ text: String) {
        for byte in text.utf8 {
            if byte < 64 {
                low |= 1 << byte
            } else if byte < 128 {
                high |= 1 << (byte - 64)
            }
        }
    }

    func has(_ marks: Unicode.Scalar...) -> Bool {
        marks.allSatisfy { mark in
            let byte = UInt8(mark.value)
            return byte < 64 ? low & (1 << byte) != 0 : high & (1 << (byte - 64)) != 0
        }
    }
}
