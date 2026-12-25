import BrowserCore
import Foundation
import Marfa

/// The item counts by type, read from the copy.
struct CopyCounts: OwnerCountSource {
    let read: @Sendable (_ everyState: Bool) async throws -> [String: Int]

    func typeCounts(everyState: Bool) async throws -> [String: Int] { try await read(everyState) }
}

/// The titles of the items with some IDs, read from the copy.
protocol OwnerTitleSource: Sendable {
    /// The title of each of `ids` the copy holds, by ID; an item it does not hold is left out.
    func titles(of ids: [String]) async throws -> [String: String]
}

/// The titles of items, read from the copy.
struct CopyTitles: OwnerTitleSource {
    let read: @Sendable ([String]) async throws -> [String: String]

    func titles(of ids: [String]) async throws -> [String: String] { try await read(ids) }
}

/// The tags in use, read from the copy.
protocol OwnerTagSource: Sendable {
    func tags() async throws -> TagReading
}

/// The tags in use, read from the copy.
struct CopyTags: OwnerTagSource {
    let read: @Sendable () async throws -> TagReading

    func tags() async throws -> TagReading { try await read() }
}
