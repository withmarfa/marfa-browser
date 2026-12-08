import BrowserCore
import Foundation
import Marfa
import Observation

/// An ``ItemListing`` that reads from the copy, and from the Marfa's own pages once the copy refuses its filter.
///
/// The copy answers a `backref` condition only where it holds that edge type whole, and refuses it `invalid` where it
/// does not. Then this listing reads the same query from the Marfa a page at a time, as a saved view and the Bin are
/// read. Any other failure, such as being offline, stays with the copy's listing, which says why.
@MainActor
@Observable
final class CopyOrServerListing: ItemListing {
    private var current: any ItemListing
    /// Whether the copy refused the filter and the Marfa's pages are read instead.
    private(set) var readsTheMarfa = false
    @ObservationIgnored private let fallback: @MainActor () -> any ItemListing
    @ObservationIgnored private var watching: Task<Void, Never>?

    /// - Parameters:
    ///   - first: The listing over the copy.
    ///   - fallback: Makes the listing over the Marfa's pages, only if the copy refuses.
    init(first: any ItemListing, fallback: @escaping @MainActor () -> any ItemListing) {
        current = first
        self.fallback = fallback
        watching = Task { [weak self] in
            let refusals = Observations { [first] in Self.refusesFilter(first.error) }
            for await refused in refusals where refused {
                self?.fallBack()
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

    private func fallBack() {
        guard !readsTheMarfa else { return }
        let query = current.query
        let paged = fallback()
        paged.change(to: query)
        current = paged
        readsTheMarfa = true
    }

    var query: ItemQuery { current.query }
    var count: Int { current.count }
    var completeness: Completeness { current.completeness }
    var isLoading: Bool { current.isLoading }
    var error: (any Error)? { readsTheMarfa || !Self.refusesFilter(current.error) ? current.error : nil }
    var connection: CopyConnection { current.connection }
    var hasMore: Bool { current.hasMore }

    func id(at index: Int) -> String? { current.id(at: index) }
    func row(at index: Int) -> ItemRow? { current.row(at: index) }
    func version(at index: Int) -> Int64? { current.version(at: index) }
    func prefetch(_ visible: Range<Int>) { current.prefetch(visible) }
    func change(to query: ItemQuery) { current.change(to: query) }
    func refresh() async { await current.refresh() }
}
