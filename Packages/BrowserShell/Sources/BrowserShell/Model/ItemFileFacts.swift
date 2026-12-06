import AVFoundation
import Foundation
import ImageIO
import Observation
import PDFKit

/// What reading a file itself says about it.
///
/// A field is `nil` where the file does not say.
struct FileMeasure: Equatable, Sendable {
    var bytes: Int64?
    var pages: Int?
    var width: Int?
    var height: Int?
    var seconds: Double?
}

/// The facts of the open item's file, read from the file the viewer shows, for the panel.
///
/// The catalog holds no size, page count, dimensions or length for a file, so they are read from the copy the page
/// already has.
@MainActor
@Observable
final class ItemFileFactsModel {
    private(set) var facts: [ItemFact] = []

    func reset() {
        facts = []
    }

    /// Reads `url`, a file the viewer for `kind` shows.
    func read(_ url: URL, kind: ItemPageKind) async {
        let measure = await ItemFileFacts.measure(url, kind: kind)
        if !Task.isCancelled { facts = ItemFileFacts.facts(of: measure) }
    }
}

enum ItemFileFacts {
    /// Reads the size of the file and, by what the viewer shows, its pages, its dimensions or its length.
    @concurrent static func measure(_ url: URL, kind: ItemPageKind) async -> FileMeasure {
        var measure = FileMeasure()
        measure.bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(Int64.init)
        switch kind {
        case .pdf:
            measure.pages = PDFDocument(url: url)?.pageCount
        case .picture:
            if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            {
                measure.width = properties[kCGImagePropertyPixelWidth] as? Int
                measure.height = properties[kCGImagePropertyPixelHeight] as? Int
            }
        case .audio, .video:
            let seconds = try? await AVURLAsset(url: url).load(.duration).seconds
            measure.seconds = seconds.flatMap { $0.isFinite ? $0 : nil }
        case .standard, .webPage, .conversation:
            break
        }
        return measure
    }

    /// The facts to show for a measure: only those the file gave.
    static func facts(of measure: FileMeasure) -> [ItemFact] {
        var facts: [ItemFact] = []
        if let bytes = measure.bytes {
            facts.append(ItemFact(label: ItemWords.size, value: bytes.formatted(.byteCount(style: .file))))
        }
        if let pages = measure.pages, pages > 0 {
            facts.append(ItemFact(label: ItemWords.pages, value: pages.formatted()))
        }
        if let width = measure.width, let height = measure.height, width > 0, height > 0 {
            let value = ItemWords.dimensions(width: width, height: height)
            facts.append(ItemFact(label: ItemWords.dimensions, value: value))
        }
        if let seconds = measure.seconds, seconds > 0 {
            facts.append(ItemFact(label: ItemWords.length, value: Playback.clock(seconds)))
        }
        return facts
    }
}
