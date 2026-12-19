import AppKit
import BrowserCore
import BrowserDesign
import ImageIO
import UniformTypeIdentifiers

/// What a card reads to show more than its row holds, in the order a card looks for one.
enum CardSource: Hashable {
    /// The item's own small picture.
    case thumbnail
    /// A picture this Mac draws of the item's file: an image or a video's frame, or, where `isPage`, a document's
    /// first page.
    case file(CardFile, mimeType: String, isPage: Bool)
    /// The picture of the album the item is in, lent to an item with none of its own, and when the album last
    /// changed.
    case cover(id: String, updated: Date)
    /// A map of where the item is.
    case map(CardPlace)

    /// The kinds of file whose first page a card shows.
    private static let pageTypes: [UTType] = [
        .pdf, .html, .webArchive, .text, .presentation, .spreadsheet, .compositeContent,
    ]

    /// What the card of `row` reads, or `nil` where it shows only what its row holds.
    static func of(_ row: ItemRow, lineage: [String]) -> CardSource? {
        if row.hasThumbnail { return .thumbnail }
        guard let card = row.card else { return nil }
        let file = card.file.flatMap { file in
            card.mimeType.flatMap { mime in UTType(mimeType: mime).map { (file: file, mime: mime, type: $0) } }
        }
        if let file, file.type.conforms(to: .image) || file.type.conforms(to: .movie) {
            return .file(file.file, mimeType: file.mime, isPage: false)
        }
        if case .album(let album, let updated)? = card.cover { return .cover(id: album, updated: updated) }
        if let place = card.place, lineage.contains("core.event") || lineage.contains("core.entity.place") {
            return .map(place)
        }
        if let file, pageTypes.contains(where: file.type.conforms) {
            return .file(file.file, mimeType: file.mime, isPage: true)
        }
        return nil
    }
}

/// What a card asks to read: the item whose picture it shows, which version of it, and how a map is drawn.
struct CardPictureAsk: Hashable {
    let id: String
    let updated: Date
    let source: CardSource
    /// A map's size in points, which is zero until its card is measured.
    let mapSize: Size
    /// The screen's scale and whether the map is in the dark style; for a map only.
    let scale: CGFloat
    let dark: Bool

    struct Size: Hashable {
        var width: CGFloat
        var height: CGFloat
    }

    /// The widths a map is drawn at go up in steps of this, so a window being resized draws only a few maps.
    static let mapStep: CGFloat = 40

    /// What the card of `row` asks to read, or `nil` where it reads nothing.
    ///
    /// A collection's card shows its first member, so it asks for the member's picture.
    init?(_ row: ItemRow, names: TypeNames, matWidth: CGFloat, scale: CGFloat, dark: Bool) {
        let isCollection = CardFaces.isCollection(row, names: names)
        let shown: ItemRow
        if isCollection {
            guard case .first(let member)? = row.card?.member else { return nil }
            shown = member
        } else {
            shown = row
        }
        guard let source = CardSource.of(shown, lineage: ItemPageKind.lineage(of: shown.type, in: names)) else {
            return nil
        }
        id = shown.id
        updated = shown.updated
        self.source = source
        if case .map = source {
            let width = (matWidth / Self.mapStep).rounded(.up) * Self.mapStep
            let size = width > 0 ? CardFace.mapSize(matWidth: width, inStack: isCollection) : .zero
            mapSize = Size(width: size.width.rounded(), height: size.height.rounded())
            self.scale = scale
            self.dark = dark
        } else {
            mapSize = Size(width: 0, height: 0)
            self.scale = 0
            self.dark = false
        }
    }

    /// What the card shows the picture as.
    var kind: CardPictureKind {
        switch source {
        case .thumbnail, .cover: .picture
        case .file(_, _, let isPage): isPage ? .page : .picture
        case .map: .map
        }
    }

    /// The name the picture is kept under: one item's version, one file, or one map.
    ///
    /// A lent cover is kept under the album's version, so the album's card and its songs' share one picture.
    var key: String {
        switch source {
        case .thumbnail: "\(id)@\(updated.timeIntervalSinceReferenceDate)"
        case .cover(let album, let updated): "\(album)@\(updated.timeIntervalSinceReferenceDate)"
        case .file(let file, _, let isPage): "\(file.hash) \(isPage ? "page" : "picture")"
        case .map(let place):
            "\(place.latitude),\(place.longitude) \(mapSize.width)x\(mapSize.height)@\(scale)\(dark ? " dark" : "")"
        }
    }

    /// The longest side of the picture as kept, in pixels.
    var longestSide: Int {
        switch kind {
        case .picture: CardPictures.longestSide
        case .page: Int(CardPictures.pageSize.height * CardPictures.fileScale)
        case .map: max(CardPictures.longestSide, Int((max(mapSize.width, mapSize.height) * scale).rounded(.up)))
        }
    }
}

/// Where a card sits: every card in one place is as wide as the others there.
enum CardPlacement {
    /// A grid of cards, as the Items gallery and the Collections page show.
    case grid
    /// Home's line of the Library's newest cards.
    case home
}

/// How a card shows a picture it read.
enum CardPictureKind {
    /// On its own, as the item's picture.
    case picture
    /// On a sheet, from its top, as a document's first page.
    case page
    /// Filling the mat, with a pin at its middle.
    case map
}

/// The pictures on the cards on screen, kept small: an item's own, one this Mac draws of its file, its album's, or a
/// map.
///
/// A picture is read when its card appears and dropped when the cache is full, so a gallery of any length holds only
/// a few hundred small pictures.
@MainActor
final class CardPictures {
    /// The longest side of a kept picture, in pixels: a card's preview at twice its width.
    nonisolated static let longestSide = 480
    /// The most memory the kept pictures may hold, counted as four bytes a pixel.
    nonisolated static let memoryLimit = 64 * 1024 * 1024
    /// The box this Mac draws a file's picture to fit, in points, and the box for a document's first page.
    static let pictureSize = CGSize(width: 240, height: 240)
    nonisolated static let pageSize = CGSize(width: 240, height: 320)
    /// The scale a file's picture is drawn at, whatever the screen's.
    nonisolated static let fileScale: CGFloat = 2
    /// How long a picture that could not be read is left before a card asks for it again.
    static let retryAfter: Duration = .seconds(300)
    private let cache = NSCache<NSString, NSImage>()
    private let settle: Duration
    /// The places for reads from this Mac and for maps.
    let gate: LoadGate
    /// The one place for a file downloaded for its picture, which cannot be canceled once it starts, so other
    /// pictures never wait behind it.
    let downloads = LoadGate(limit: 1)
    private var failed: [String: ContinuousClock.Instant] = [:]
    /// The cards waiting on a picture another card is reading, by the picture's key.
    private var reading: [String: [CheckedContinuation<NSImage??, Never>]] = [:]
    /// The width the cards in each place were last measured at.
    private var matWidths: [CardPlacement: CGFloat] = [:]

    /// - Parameters:
    ///   - settle: How long a card must stay before its picture is read, so a card scrolled past reads nothing.
    ///   - limit: The most pictures read at once, apart from a download.
    init(settle: Duration = .milliseconds(150), limit: Int = 4) {
        self.settle = settle
        gate = LoadGate(limit: limit)
        cache.totalCostLimit = Self.memoryLimit
    }

    func cached(_ ask: CardPictureAsk) -> NSImage? { cache.object(forKey: ask.key as NSString) }

    /// The width a card at `placement` asks for its map at: its own once `measured`, and until then the width the
    /// cards there were last measured at, so a card coming on screen finds a map already read on its first frame.
    func matWidth(measured: CGFloat?, at placement: CardPlacement) -> CGFloat {
        measured ?? matWidths[placement] ?? 0
    }

    func measured(_ width: CGFloat, at placement: CardPlacement) { matWidths[placement] = width }

    /// The picture a card asks for, from the cache or read for it, or `nil` where there is none, it cannot be read
    /// or the caller's task was cancelled first.
    ///
    /// One that cannot be read is not asked for again for ``retryAfter``. Cards asking for one picture at once, such
    /// as the songs of one album, share one read; where the card reading it leaves first, the next reads it.
    func picture(for ask: CardPictureAsk, from previews: any ItemPreviewing) async -> NSImage? {
        let key = ask.key
        if let kept = cache.object(forKey: key as NSString) { return kept }
        if case .map = ask.source, ask.mapSize.width <= 0 { return nil }
        if hasFailed(key) { return nil }
        if settle > .zero { try? await Task.sleep(for: settle) }
        while !Task.isCancelled {
            if let kept = cache.object(forKey: key as NSString) { return kept }
            if hasFailed(key) { return nil }
            guard reading[key] != nil else { break }
            let shared = await withCheckedContinuation { reading[key]?.append($0) }
            if let shared { return shared }
        }
        guard !Task.isCancelled else { return nil }
        reading[key] = []
        let image = await load(ask, key: key, from: previews)
        let finished = !Task.isCancelled
        for waiting in reading.removeValue(forKey: key) ?? [] {
            waiting.resume(returning: finished ? .some(image) : .none)
        }
        return image
    }

    private func hasFailed(_ key: String) -> Bool {
        failed[key].map { $0.duration(to: .now) < Self.retryAfter } ?? false
    }

    /// The picture read and kept, or `nil` where it cannot be read or the caller's task was cancelled first.
    private func load(_ ask: CardPictureAsk, key: String, from previews: any ItemPreviewing) async -> NSImage? {
        guard !Task.isCancelled,
            var read = await gate.run({ await Self.read(ask, from: previews, download: false) })
        else { return nil }
        if case .needsDownload = read {
            guard !Task.isCancelled,
                let downloaded = await downloads.run({ await Self.read(ask, from: previews, download: true) })
            else { return nil }
            read = downloaded
        }
        guard !Task.isCancelled else { return nil }
        let image =
            if case .made(let picture) = read {
                await Self.image(from: picture.bytes, longestSide: ask.longestSide)
            } else {
                NSImage?.none
            }
        guard !Task.isCancelled else { return nil }
        guard let image else {
            failed[key] = .now
            return nil
        }
        failed[key] = nil
        cache.setObject(
            image, forKey: key as NSString, cost: Int(image.size.width) * Int(image.size.height) * 4)
        return image
    }

    private static func read(_ ask: CardPictureAsk, from previews: any ItemPreviewing, download: Bool) async
        -> CardFilePicture
    {
        let picture: ItemThumbnail?
        switch ask.source {
        case .thumbnail:
            picture = try? await previews.thumbnail(of: ask.id)
        case .cover(let album, _):
            picture = try? await previews.thumbnail(of: album)
        case .file(let file, let mimeType, let isPage):
            return await previews.cardPicture(
                of: file, mimeType: mimeType, size: isPage ? pageSize : pictureSize, scale: fileScale,
                download: download)
        case .map(let place):
            picture = await previews.cardMap(
                of: place, size: CGSize(width: ask.mapSize.width, height: ask.mapSize.height), scale: ask.scale,
                dark: ask.dark)
        }
        return picture.map(CardFilePicture.made) ?? .none
    }

    /// The picture's bytes cut down to `longestSide` pixels, decoded off the caller's actor.
    @concurrent static func image(from bytes: Data, longestSide: Int) async -> NSImage? {
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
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

    /// How many are waiting for a place.
    var queued: Int { waiting.count }

    /// What `work` answers, run once a place is free and giving the place back however it ends, or `nil` where the
    /// task is cancelled before a place is free.
    func run<Answer>(_ work: () async -> Answer) async -> Answer? {
        guard await enter() else { return nil }
        defer { leave() }
        return await work()
    }

    /// Waits for a place, and returns `false` without taking one when the task is cancelled first.
    private func enter() async -> Bool {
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
    private func leave() {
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
