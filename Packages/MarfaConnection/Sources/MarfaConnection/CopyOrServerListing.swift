import BrowserCore
import Foundation
import Marfa
import Observation

/// An ``ItemListing`` that reads from the copy, and from the Marfa's own pages once the copy refuses its filter.
///
/// The copy answers a `backref` condition only where it holds that edge type whole, and refuses it `invalid` where it
/// does not. Then this listing reads the same query from the Marfa a page at a time, as the Bin is read. While the
/// Marfa cannot be reached, that read fails and says why, and Try Again asks the Marfa again.
@MainActor
@Observable
final class CopyOrServerListing: ItemListing {
    typealias Make = @MainActor (ItemQuery) -> any ItemListing

    private(set) var query: ItemQuery
    private var current: any ItemListing
    /// Whether the copy refused the filter and the Marfa's pages are read instead.
    private(set) var readsTheMarfa = false
    @ObservationIgnored private let fallback: Make
    @ObservationIgnored private var watching: Task<Void, Never>?

    /// - Parameters:
    ///   - first: The listing over the copy.
    ///   - fallback: Makes the listing of a query over the Marfa's pages, only if the copy refuses.
    init(first: any ItemListing, fallback: @escaping Make) {
        query = first.query
        current = first
        self.fallback = fallback
        watching = Task { [weak self, first] in
            let refusals = Observations { [first] in Self.refusesFilter(first.error) }
            for await refused in refusals where refused {
                guard let self, !Task.isCancelled else { return }
                readTheMarfa()
                return
            }
        }
    }

    isolated deinit {
        watching?.cancel()
    }

    /// Whether `error` is the copy refusing a filter it cannot answer.
    nonisolated static func refusesFilter(_ error: (any Error)?) -> Bool {
        guard case .invalid = error as? MarfaError else { return false }
        return true
    }

    private func readTheMarfa() {
        current = fallback(query)
        readsTheMarfa = true
    }

    var count: Int { current.count }
    var total: Int? { current.total }
    var completeness: Completeness { current.completeness }
    var isLoading: Bool { current.isLoading }
    var error: (any Error)? { !readsTheMarfa && Self.refusesFilter(current.error) ? nil : current.error }
    var connection: CopyConnection { current.connection }
    var hasMore: Bool { current.hasMore }

    func id(at index: Int) -> String? { current.id(at: index) }
    func row(at index: Int) -> ItemRow? { current.row(at: index) }
    func version(at index: Int) -> Int64? { current.version(at: index) }
    func updated(at index: Int) -> Date? { current.updated(at: index) }
    func prefetch(_ visible: Range<Int>) { current.prefetch(visible) }
    func change(to query: ItemQuery) {
        guard query != self.query else { return }
        self.query = query
        current.change(to: query)
    }

    func refresh() async {
        await current.refresh()
    }
}
