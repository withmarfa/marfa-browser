import Foundation

/// Reads or makes the picture a card shows of an item, beyond what its row holds.
///
/// It changes nothing.
@MainActor
public protocol ItemPreviewing: AnyObject, Sendable {
    /// The bytes of the item's small picture, read from the copy with no request, or `nil` where the
    /// item has none.
    func thumbnail(of itemID: String) async throws -> ItemThumbnail?

    /// A map of `place` from Apple Maps, `size` points across at `scale`, in the dark style where `dark`, or `nil`
    /// where none can be made, as when this Mac is offline.
    func cardMap(of place: CardPlace, size: CGSize, scale: CGFloat, dark: Bool) async -> ItemThumbnail?

    /// The first page or frame of `file`, whose type is `mimeType`, drawn on this Mac to fit `size` points at
    /// `scale`.
    ///
    /// A file whose bytes are not on this Mac is downloaded only where `download` is set, and only when it is known
    /// to be small enough; otherwise the answer says it needs downloading. A download cannot be canceled once it
    /// starts.
    func cardPicture(of file: CardFile, mimeType: String, size: CGSize, scale: CGFloat, download: Bool) async
        -> CardFilePicture
}

/// What reading a card's picture of a file found.
public enum CardFilePicture: Hashable, Sendable {
    case made(ItemThumbnail)
    /// The file's bytes are not on this Mac, and it is small enough to download for its picture.
    case needsDownload
    /// No picture can be made: the file is too large to download, or this Mac cannot draw it.
    case none
}

/// An item's small picture as the copy holds it.
public struct ItemThumbnail: Hashable, Sendable {
    public var bytes: Data

    public init(bytes: Data) {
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
