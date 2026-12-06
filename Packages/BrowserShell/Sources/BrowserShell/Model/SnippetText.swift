import Foundation

/// Reads a search excerpt, which Marfa gives as HTML: the text escaped, and each match in `<mark>` tags.
///
/// The shell never shows the markup. It reads the excerpt into text and the parts that matched, and styles those. A tag
/// the person typed arrives escaped, so it is read as text and never as a tag.
enum SnippetText {
    /// The excerpt as text, and the parts of it that matched.
    struct Parsed: Equatable {
        var text: String
        var matches: [Range<String.Index>]

        /// The words that matched, in order.
        var matched: [String] { matches.map { String(text[$0]) } }
    }

    /// The excerpt as text to show, with each match emphasised.
    static func attributed(_ html: String) -> AttributedString {
        let parsed = parse(html)
        var styled = AttributedString(parsed.text)
        for match in parsed.matches {
            guard let range = Range(match, in: styled) else { continue }
            styled[range].inlinePresentationIntent = .stronglyEmphasized
        }
        return styled
    }

    /// Reads the excerpt in one pass, so text that was escaped twice is unescaped once.
    ///
    /// A tag other than `mark` is dropped, an entity it does not know is kept as written, and a line break becomes a
    /// space. A match the excerpt cuts off before its closing tag runs to the end.
    static func parse(_ html: String) -> Parsed {
        var text = ""
        var spans: [Range<Int>] = []
        var matchStart: Int?
        var rest = html[...]
        while let character = rest.first {
            if character == "<", let (tag, after) = tag(at: rest) {
                switch tag {
                case .markOpen:
                    if matchStart == nil { matchStart = text.utf8.count }
                case .markClose:
                    if let start = matchStart { spans.append(start..<text.utf8.count) }
                    matchStart = nil
                case .other:
                    break
                }
                rest = rest[after...]
            } else if character == "&", let (decoded, after) = entity(at: rest) {
                text.unicodeScalars.append(decoded)
                rest = rest[after...]
            } else {
                text.append(character.isNewline ? " " : character)
                rest = rest.dropFirst()
            }
        }
        if let start = matchStart, start < text.utf8.count { spans.append(start..<text.utf8.count) }

        let utf8 = text.utf8
        let matches = spans.filter { !$0.isEmpty }.map { span in
            let start = utf8.index(utf8.startIndex, offsetBy: span.lowerBound)
            return start..<utf8.index(utf8.startIndex, offsetBy: span.upperBound)
        }
        return Parsed(text: text, matches: matches)
    }

    private enum Tag {
        case markOpen
        case markClose
        case other
    }

    /// The tag that starts at the `<` that begins `text`, and where it ends, or `nil` when the `<` is only a character.
    private static func tag(at text: Substring) -> (Tag, Substring.Index)? {
        let inside = text.dropFirst()
        guard let close = inside.firstIndex(of: ">") else { return nil }
        var name = inside[..<close]
        let closing = name.first == "/"
        if closing { name = name.dropFirst() }
        guard let first = name.first, first.isASCII, first.isLetter, !name.contains("<") else { return nil }
        let word = name.prefix { $0.isASCII && ($0.isLetter || $0.isNumber) }.lowercased()
        let after = text.index(after: close)
        guard word == "mark" else { return (.other, after) }
        return (closing ? .markClose : .markOpen, after)
    }

    private static let named: [Substring: Unicode.Scalar] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}",
    ]

    /// The character an entity at the `&` that begins `text` stands for, and where the entity ends.
    private static func entity(at text: Substring) -> (Unicode.Scalar, Substring.Index)? {
        let inside = text.dropFirst().prefix(10)
        guard let end = inside.firstIndex(of: ";") else { return nil }
        let name = inside[..<end]
        let after = text.index(after: end)
        if let scalar = named[name] { return (scalar, after) }
        guard name.first == "#" else { return nil }
        let digits = name.dropFirst()
        let value =
            digits.first == "x" || digits.first == "X" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
        guard let value, value != 0, let scalar = Unicode.Scalar(value) else { return nil }
        return (scalar, after)
    }
}
