import Foundation

/// Reads what a card shows of an item beyond its row: the first words of its text and its small picture.
///
/// It changes nothing. A read names only the cards on screen, and an answer holds no more than a card draws, so no
/// whole text is kept.
@MainActor
public protocol ItemPreviewing: AnyObject, Sendable {
    /// The first lines of the text of each item in `itemIDs`, read together in one read.
    ///
    /// An item that holds no text, or that the copy does not hold, has no entry.
    func excerpts(of itemIDs: [String]) async throws -> [String: String]
    /// The bytes of the item's small picture and its media type, read from the copy with no request, or `nil` where the
    /// item has none.
    func thumbnail(of itemID: String) async throws -> ItemThumbnail?
}

/// An item's small picture as the copy holds it.
public struct ItemThumbnail: Hashable, Sendable {
    /// The media type of ``bytes``, such as `image/jpeg`.
    public var mimeType: String
    public var bytes: Data

    public init(mimeType: String, bytes: Data) {
        self.mimeType = mimeType
        self.bytes = bytes
    }
}

/// The first words of an item's text, cut for a card.
public enum TextExcerpt {
    /// The most lines an excerpt holds.
    public static let mostLines = 6
    /// The most characters an excerpt holds.
    public static let mostCharacters = 280

    /// The first lines of `text` that say something, or `nil` where it says nothing.
    ///
    /// It reads only the start of the text and never changes it. Blank lines are left out, the `#` marks of a heading
    /// are not shown, and a first line that repeats the item's `title` is left out because the card shows the title.
    public static func of(_ text: String, title: String? = nil) -> String? {
        var lines: [String] = []
        var length = 0
        var isFirst = true
        for line in text.split(omittingEmptySubsequences: true, whereSeparator: \.isNewline) {
            let words = line.drop { $0 == " " || $0 == "\t" }
            guard !words.isEmpty else { continue }
            let shown = Self.withoutHeadingMarks(words)
            defer { isFirst = false }
            if isFirst, let title, shown == title.trimmingCharacters(in: .whitespaces) { continue }
            guard !shown.isEmpty else { continue }
            lines.append(String(shown))
            length += shown.count
            if lines.count == mostLines || length >= mostCharacters { break }
        }
        guard !lines.isEmpty else { return nil }
        let joined = lines.joined(separator: "\n")
        return joined.count > mostCharacters ? String(joined.prefix(mostCharacters)) + "…" : joined
    }

    private static func withoutHeadingMarks(_ line: Substring) -> Substring {
        let hashes = line.prefix { $0 == "#" }
        guard (1...6).contains(hashes.count) else { return line }
        let rest = line.dropFirst(hashes.count)
        guard rest.first == " " || rest.first == "\t" else { return line }
        return rest.drop { $0 == " " || $0 == "\t" }
    }
}

/// How many items of each type a list holds, by the type each item has.
public enum TypeCounts {
    /// Sums each type's own count with those of the types beneath it, because narrowing by a type lists its subtypes
    /// too.
    ///
    /// - Parameters:
    ///   - own: The count of each type by the type its items have.
    ///   - types: The types, which name each one's parent.
    /// - Returns: The count of every type in `types`, with 0 for a type that holds none.
    public static func including(subtypes own: [String: Int], in types: [TypeEntry]) -> [String: Int] {
        let parents = Dictionary(types.map { ($0.id, $0.parent) }, uniquingKeysWith: { first, _ in first })
        var total: [String: Int] = Dictionary(types.map { ($0.id, 0) }, uniquingKeysWith: { first, _ in first })
        for (type, count) in own {
            var current: String? = type
            var seen: Set<String> = []
            while let id = current, seen.insert(id).inserted {
                total[id, default: 0] += count
                current = parents[id] ?? nil
            }
        }
        return total
    }

    /// The count of all items: each item has one type, so this is the sum of the counts by type.
    public static func all(_ own: [String: Int]) -> Int { own.values.reduce(0, +) }
}
