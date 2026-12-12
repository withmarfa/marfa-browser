import BrowserCore
import Foundation
import Marfa
import Observation

/// The tags in use on the owner's items, and the two Marfa keeps for itself.
///
/// The model holds the counts the copy gives, one count a tag, and never reads an item list.
@MainActor @Observable
final class TagsModel {
    /// The tags Marfa keeps for itself, in the order the page lists them.
    static let marfaOwn = ["favorite", "conflicted-copy"]

    private(set) var load: OwnerLoad = .notLoaded
    private(set) var tags: [TagUse] = []
    /// How far the copy's counts can be trusted, or `nil` before a read has answered.
    private(set) var completeness: Completeness?
    private(set) var problem: OwnerFailure?

    /// Whether the copy is still filling, so the counts are not final yet.
    var isPartial: Bool { completeness == .partial }
    /// Whether the counts are final: the copy holds every item and has not gone stale.
    var isFinal: Bool { completeness == .complete }

    private let context: OwnerContext
    private let source: (any OwnerTagSource)?

    init(context: OwnerContext, source: (any OwnerTagSource)?) {
        self.context = context
        self.source = source
    }

    func reload() async {
        guard let source else {
            load = .loaded
            return
        }
        if tags.isEmpty { load = .loading }
        let result = await context.callAny { _ in try await source.tags() }
        switch result {
        case .success(let read):
            tags = read.tags
            completeness = read.completeness
            problem = nil
            load = .loaded
        case .failure(let failure):
            load = load.after(failure)
            if load.failure != nil { problem = failure }
        }
    }

    /// The tags the page lists: Marfa's own first, in their fixed order, then the owner's most used first.
    ///
    /// A Marfa tag the copy does not list shows a count of 0. A query keeps the tags whose name contains it, ignoring
    /// case.
    static func listing(of tags: [TagUse], matching query: String = "") -> TagListing {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        func matches(_ name: String) -> Bool {
            query.isEmpty || name.localizedStandardContains(query)
        }
        let marfa = marfaOwn.map { name in
            TagUse(name: name, count: tags.first { $0.name == name }?.count ?? 0)
        }
        let yours = tags.filter { !marfaOwn.contains($0.name) }.sorted { first, second in
            let (a, b) = (first.count ?? 0, second.count ?? 0)
            if a != b { return a > b }
            return first.name.localizedStandardCompare(second.name) == .orderedAscending
        }
        return TagListing(
            marfa: marfa.filter { matches($0.name) }, yours: yours.filter { matches($0.name) })
    }
}

/// The tags the Tags page lists, in two groups.
struct TagListing: Hashable, Sendable {
    /// Marfa's own tags, in their fixed order.
    let marfa: [TagUse]
    /// The owner's tags, most used first.
    let yours: [TagUse]
}
