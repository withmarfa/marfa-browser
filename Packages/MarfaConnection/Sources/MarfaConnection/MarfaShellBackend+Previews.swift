import BrowserCore
import Foundation
import Marfa

extension MarfaShellBackend {
    // MARK: ItemPreviewing

    public func thumbnail(of itemID: String) async throws -> ItemThumbnail? {
        try await reads.thumbnail(of: itemID).map { ItemThumbnail(mimeType: $0.mimeType, bytes: $0.bytes) }
    }

    // MARK: ItemCounting

    public func typeCounts(for query: ItemQuery) async throws -> [String: Int] {
        let filters = try Self.statsFilters(for: query.filters)
        let groups = try await server.typeStats(filters)
        return Dictionary(
            groups.map { ($0.key, Int(clamping: $0.count)) }, uniquingKeysWith: { first, second in first + second })
    }

    /// The server's count filters for what a list selects, without the list's types.
    ///
    /// A list holds active items unless it names states, and the server counts every state unless it is told, so the
    /// states are always spelled out. The server's counts take no tags, so they join the filter as conditions.
    static func statsFilters(for list: ListFilters) throws(DataError) -> ItemStatsFilters {
        var filter = list.filter
        if !list.tags.isEmpty {
            let tags = list.tags.map {
                FilterNode.condition(FilterCondition(field: .tags, operator: .contains, value: .text($0)))
            }
            filter = try PlaceReading.filter(all: tags, with: list.filter)
        }
        return ItemStatsFilters(
            types: nil, states: list.allStates ? nil : list.states ?? [.active], tier: list.tier,
            occurredAfter: list.occurredAfter, occurredBefore: list.occurredBefore, source: list.source,
            updatedAfter: list.updatedAfter, updatedBefore: list.updatedBefore, filter: filter, beneath: list.beneath)
    }
}
