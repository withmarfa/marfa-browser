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
    /// The most memory the kept pictures may hold, counted as four bytes a pixel.
    nonisolated static let memoryLimit = 64 * 1024 * 1024
    private let cache = NSCache<NSString, NSImage>()
    private let settle: Duration
    private let gate: LoadGate
    private var failed: Set<String> = []

    /// - Parameters:
    ///   - settle: How long a card must stay before its picture is read, so a card scrolled past reads nothing.
    ///   - limit: The most pictures read at once.
    init(settle: Duration = .milliseconds(150), limit: Int = 4) {
        self.settle = settle
        gate = LoadGate(limit: limit)
        cache.totalCostLimit = Self.memoryLimit
    }

    /// Whether an item of this type shows its own picture on its card.
    static func showsPicture(type: String, in types: TypeNames) -> Bool {
        ItemPageKind.of(type: type, in: types) == .picture
    }

    func cached(for row: ItemRow) -> NSImage? { cache.object(forKey: Self.key(row) as NSString) }

    /// The picture of an item, from the cache or the item's file, or `nil` where it has none, cannot be read or the
    /// caller's task was cancelled first.
    func picture(for row: ItemRow, from files: any ItemFileAccess) async -> NSImage? {
        if let kept = cached(for: row) { return kept }
        let key = Self.key(row)
        if failed.contains(key) { return nil }
        if settle > .zero { try? await Task.sleep(for: settle) }
        guard !Task.isCancelled, await gate.enter() else { return nil }
        defer { gate.leave() }
        guard let url = try? await files.fileCopy(of: row.id) else {
            if !Task.isCancelled { failed.insert(key) }
            return nil
        }
        defer { ItemFileLoad.remove(url) }
        guard !Task.isCancelled else { return nil }
        let image = await Self.thumbnail(of: url)
        guard !Task.isCancelled else { return nil }
        guard let image else {
            failed.insert(key)
            return nil
        }
        cache.setObject(
            image, forKey: key as NSString, cost: Int(image.size.width) * Int(image.size.height) * 4)
        return image
    }

    private static func key(_ row: ItemRow) -> String {
        "\(row.id)@\(row.updated.timeIntervalSinceReferenceDate)"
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

/// Lets a few loads run at once and the rest wait their turn, in the order they asked.
@MainActor
final class LoadGate {
    private let limit: Int
    private var running = 0
    private var waiting: [(id: UInt, continuation: CheckedContinuation<Bool, Never>)] = []
    private var next: UInt = 0

    init(limit: Int) { self.limit = limit }

    /// Waits for a place, and returns `false` without taking one when the task is cancelled first.
    func enter() async -> Bool {
        if Task.isCancelled { return false }
        if running < limit {
            running += 1
            return true
        }
        let id = next
        next += 1
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(returning: false)
                } else {
                    waiting.append((id, continuation))
                }
            }
        } onCancel: {
            Task { @MainActor in self.cancel(id) }
        }
    }

    /// Gives a place back, to the one that has waited longest.
    func leave() {
        if waiting.isEmpty {
            running -= 1
        } else {
            waiting.removeFirst().continuation.resume(returning: true)
        }
    }

    private func cancel(_ id: UInt) {
        guard let at = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting.remove(at: at).continuation.resume(returning: false)
    }
}
