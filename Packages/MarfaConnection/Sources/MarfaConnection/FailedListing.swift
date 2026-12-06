import BrowserCore
import Foundation
import Marfa
import Observation

/// The listing of a place that cannot be read.
///
/// A place narrowed by a filter that cannot be made is one. The listing is empty and says why.
@MainActor
@Observable
final class FailedListing: ItemListing {
    private(set) var query: ItemQuery
    let error: (any Error)?

    init(query: ItemQuery, error: any Error) {
        self.query = query
        self.error = error
    }

    var count: Int { 0 }
    var completeness: Completeness { .partial }
    var isLoading: Bool { false }
    var connection: CopyConnection { .connecting }

    func id(at index: Int) -> String? { nil }
    func row(at index: Int) -> ItemRow? { nil }
    func prefetch(_ visible: Range<Int>) {}
    func change(to query: ItemQuery) { self.query = query }
    func refresh() async {}
}
