import BrowserCore
import Marfa

extension MarfaShellBackend {
    /// The tags in use, with how many items carry each, and whether the copy has counted every item yet.
    public func tagReading() async throws -> TagReading {
        TagReading(rows: try await copy.tags.counts())
    }
}

extension TagReading {
    /// The tags a copy counted, with `isWhole` taken from the copy's completeness.
    init(rows read: Rows<TagCount>) {
        self.init(
            tags: read.rows.map { TagUse(name: $0.tag, count: $0.count) }, isWhole: read.completeness == .complete)
    }
}
