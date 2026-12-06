import Foundation
import Marfa
import Observation
import PDFKit

/// The page count of the open item's PDF, the one file fact the item does not hold, read from the file the viewer shows.
@MainActor
@Observable
final class ItemFileFactsModel {
    private(set) var pages: Int?

    func reset() {
        pages = nil
    }

    /// Reads the page count of `url`, a file the viewer for `kind` shows.
    ///
    /// Only a PDF has one.
    func read(_ url: URL, kind: ItemPageKind) async {
        guard kind == .pdf else { return }
        let count = await ItemFileFacts.pageCount(of: url)
        if !Task.isCancelled { pages = count }
    }
}

enum ItemFileFacts {
    /// The properties of a file item that the panel shows.
    ///
    /// They are its size and, by its type, its dimensions or its length. The server fills each in from the file.
    static func names(for lineage: [String]) -> [String] {
        lineage.contains("core.file") ? ["size_bytes", "width", "height", "duration"] : []
    }

    /// The pages of a PDF, or `nil` where the file is not one that can be read.
    @concurrent static func pageCount(of url: URL) async -> Int? {
        PDFDocument(url: url)?.pageCount
    }

    /// The facts to show: only those the item holds, and the page count of a PDF where it has been read.
    static func facts(properties: JSONObject, pages: Int?) -> [ItemFact] {
        var facts: [ItemFact] = []
        if let bytes = properties["size_bytes"]?.integer, bytes >= 0 {
            facts.append(ItemFact(label: ItemWords.size, value: bytes.formatted(.byteCount(style: .file))))
        }
        if let pages, pages > 0 {
            facts.append(ItemFact(label: ItemWords.pages, value: pages.formatted()))
        }
        if let width = properties["width"]?.integer, let height = properties["height"]?.integer, width > 0, height > 0 {
            let value = ItemWords.dimensions(width: Int(clamping: width), height: Int(clamping: height))
            facts.append(ItemFact(label: ItemWords.dimensions, value: value))
        }
        if let seconds = properties["duration"]?.number, seconds.isFinite, seconds > 0 {
            facts.append(ItemFact(label: ItemWords.length, value: Playback.clock(seconds)))
        }
        return facts
    }
}
