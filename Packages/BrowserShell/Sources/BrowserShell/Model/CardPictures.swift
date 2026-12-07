import AppKit
import BrowserCore
import ImageIO

/// The pictures on the cards of the cards on screen, read once from each picture item's file and kept small.
///
/// A picture is read when its card appears and dropped when the cache is full, so a gallery of any length holds only
/// a few hundred small pictures.
@MainActor
final class CardPictures {
    /// The longest side of a kept picture, in pixels: a card's preview at twice its width.
    nonisolated static let longestSide = 480
    private let cache = NSCache<NSString, NSImage>()

    init() { cache.countLimit = 300 }

    /// Whether an item of this type shows its own picture on its card.
    static func showsPicture(type: String, in types: TypeNames) -> Bool {
        ItemPageKind.of(type: type, in: types) == .picture
    }

    func cached(for row: ItemRow) -> NSImage? { cache.object(forKey: Self.key(row)) }

    /// The picture of an item, from the cache or the item's file, or `nil` where it has none or cannot be read.
    func picture(for row: ItemRow, from files: any ItemFileAccess) async -> NSImage? {
        if let kept = cached(for: row) { return kept }
        guard let url = try? await files.fileCopy(of: row.id) else { return nil }
        defer { ItemFileLoad.remove(url) }
        guard let image = await Self.thumbnail(of: url), !Task.isCancelled else { return nil }
        cache.setObject(image, forKey: Self.key(row))
        return image
    }

    private static func key(_ row: ItemRow) -> NSString {
        "\(row.id)@\(row.updated.timeIntervalSinceReferenceDate)" as NSString
    }

    /// The file's picture cut down to ``longestSide``, decoded off the caller's actor.
    @concurrent static func thumbnail(of url: URL) async -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true,
                    kCGImageSourceThumbnailMaxPixelSize: longestSide,
                ] as CFDictionary)
        else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}
