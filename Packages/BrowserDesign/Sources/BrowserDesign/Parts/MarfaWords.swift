import SwiftUI

extension Text {
    /// Words the Marfa wrote, such as a setting's description or what needs the owner, with each span it marks as code
    /// between backticks, such as `` `backup_path` ``, set in the code font and without its backticks.
    ///
    /// A backtick with no partner is kept as it is.
    public init(marfaWords words: String) {
        self.init(MarfaWords.styled(words))
    }
}

enum MarfaWords {
    /// `words` as runs, each span between a pair of backticks marked as code.
    static func styled(_ words: String) -> AttributedString {
        var styled = AttributedString()
        var rest = Substring(words)
        while let open = rest.firstIndex(of: "`"),
            let close = rest[rest.index(after: open)...].firstIndex(of: "`")
        {
            styled += AttributedString(rest[..<open])
            var code = AttributedString(rest[rest.index(after: open)..<close])
            code.inlinePresentationIntent = .code
            styled += code
            rest = rest[rest.index(after: close)...]
        }
        styled += AttributedString(rest)
        return styled
    }
}
