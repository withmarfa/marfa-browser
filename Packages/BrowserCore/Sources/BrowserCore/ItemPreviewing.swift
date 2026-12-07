import Foundation

/// Reads the small picture a card shows of an item, beyond what its row holds.
///
/// It changes nothing, and it reads from the copy with no request.
@MainActor
public protocol ItemPreviewing: AnyObject, Sendable {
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
