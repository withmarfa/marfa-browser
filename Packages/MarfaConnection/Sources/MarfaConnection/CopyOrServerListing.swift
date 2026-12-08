import BrowserCore
import Foundation
import Marfa
import Observation

/// An ``ItemListing`` that reads from the copy, from the Marfa's own pages once the copy refuses its filter, and from
/// what the copy holds while the Marfa cannot be reached.
///
/// The copy answers a `backref` condition only where it holds that edge type whole, and refuses it `invalid` where it
/// does not. Then this listing reads the same query from the Marfa a page at a time, as a saved view and the Bin are
/// read. While the Marfa cannot be reached, it shows the offline listing instead, when there is one, and Try Again
/// asks the Marfa again. Any other failure stays with the listing that failed, which says why.
@MainActor
@Observable
final class CopyOrServerListing: ItemListing {
    /// Where the rows come from.
    enum Source: Equatable {
        case copy
        case marfa
        case offline
    }

    typealias Make = @MainActor (ItemQuery) -> any ItemListing

    private(set) var query: ItemQuery
    private var current: any ItemListing
    private(set) var source = Source.copy
    @ObservationIgnored private let fallback: Make
    @ObservationIgnored private let offline: (@MainActor (ItemQuery) -> (any ItemListing)?)?
    @ObservationIgnored private var watching: Task<Void, Never>?

    /// - Parameters:
    ///   - first: The listing over the copy.
    ///   - fallback: Makes the listing of a query over the Marfa's pages, only if the copy refuses.
    ///   - offline: Makes the listing of a query to show while the Marfa cannot be reached, or `nil` (or gives `nil`)
    ///     to show why instead.
    init(
        first: any ItemListing, fallback: @escaping Make,
        offline: (@MainActor (ItemQuery) -> (any ItemListing)?)? = nil
    ) {
        query = first.query
        current = first
        self.fallback = fallback
        self.offline = offline
        watch(first, until: Self.refusesFilter) { $0.readTheMarfa() }
    }

    isolated deinit {
        watching?.cancel()
    }

    /// Whether the copy refused the filter and the Marfa's pages, or what stands in for them offline, are read instead.
    var readsTheMarfa: Bool { source != .copy }

    /// Whether `error` is the copy refusing a filter it cannot answer.
    nonisolated static func refusesFilter(_ error: (any Error)?) -> Bool {
        guard case .invalid = error as? MarfaError else { return false }
        return true
    }

    /// Whether `error` says the Marfa cannot be reached.
    nonisolated static func cannotReach(_ error: (any Error)?) -> Bool {
        guard let error = error as? MarfaError else { return false }
        if case .noServer = error { return true }
        return error.isOffline
    }

    private func watch(
        _ listing: any ItemListing, until condition: @escaping @Sendable ((any Error)?) -> Bool,
        then act: @escaping @MainActor (CopyOrServerListing) -> Void
    ) {
        watching?.cancel()
        watching = Task { [weak self] in
            let changes = Observations { [listing] in condition(listing.error) }
            for await met in changes where met {
                guard let self, !Task.isCancelled else { return }
                act(self)
                return
            }
        }
    }

    private func readTheMarfa() {
        let marfa = fallback(query)
        current = marfa
        source = .marfa
        guard offline != nil else { return }
        watch(marfa, until: Self.cannotReach) { $0.showWhatTheCopyHolds() }
    }

    private func showWhatTheCopyHolds() {
        guard let held = offline?(query) else { return }
        current = held
        source = .offline
    }

    var count: Int { current.count }
    var completeness: Completeness { current.completeness }
    var isLoading: Bool { current.isLoading }
    var error: (any Error)? { source == .copy && Self.refusesFilter(current.error) ? nil : current.error }
    var connection: CopyConnection { current.connection }
    var hasMore: Bool { current.hasMore }

    func id(at index: Int) -> String? { current.id(at: index) }
    func row(at index: Int) -> ItemRow? { current.row(at: index) }
    func version(at index: Int) -> Int64? { current.version(at: index) }
    func prefetch(_ visible: Range<Int>) { current.prefetch(visible) }
    func change(to query: ItemQuery) {
        guard query != self.query else { return }
        self.query = query
        switch source {
        case .copy, .marfa: current.change(to: query)
        case .offline: readTheMarfa()
        }
    }

    func refresh() async {
        if source == .offline { readTheMarfa() }
        await current.refresh()
    }
}
