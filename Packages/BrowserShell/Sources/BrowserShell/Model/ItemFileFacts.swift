import Foundation
import Marfa
import Observation

/// The page count of the open item's PDF, the one file fact the item does not hold, as the viewer reports it.
@MainActor
@Observable
final class ItemFileFactsModel {
    private(set) var pages: Int?

    func reset() {
        pages = nil
    }

    /// Takes the page count the PDF viewer reads from the file it shows.
    func setPages(_ count: Int) {
        pages = count > 0 ? count : nil
    }
}

enum ItemFileFacts {
    /// The properties of a file item that the panel shows.
    ///
    /// They are its size and, by its type, its dimensions or its length. The server fills each in from the file.
    static func names(for lineage: [String]) -> [String] {
        lineage.contains("core.file") ? ["size_bytes", "width", "height", "duration"] : []
    }

    /// The facts to show: only those the item holds, and the page count of a PDF where it has been read.
    static func facts(properties: JSONObject, pages: Int?) -> [ItemFact] {
        var facts: [ItemFact] = []
        if let bytes = properties["size_bytes"]?.integer, bytes >= 0 {
            facts.append(ItemFact(label: Words.size.string, value: bytes.formatted(.byteCount(style: .file))))
        }
        if let pages, pages > 0 {
            facts.append(ItemFact(label: Words.pages.string, value: pages.formatted()))
        }
        if let width = properties["width"]?.integer, let height = properties["height"]?.integer, width > 0, height > 0 {
            let value = Words.pictureDimensions(width: Int(clamping: width), height: Int(clamping: height))
            facts.append(ItemFact(label: Words.dimensions.string, value: value))
        }
        if let seconds = properties["duration"]?.number, seconds.isFinite, seconds > 0 {
            facts.append(ItemFact(label: Words.length.string, value: Playback.clock(seconds)))
        }
        return facts
    }
}
