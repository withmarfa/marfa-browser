import BrowserCore
import Foundation
import Marfa

/// Why the data layer cannot show something yet, in words to show the person.
public enum DataError: Error, Hashable, Sendable, LocalizedError {
    /// The item, or the list, is not on this Mac yet: the copy is still being filled.
    case notHereYet
    /// The bin is kept on the Marfa and cannot be read without it.
    case binNeedsMarfa
    /// A filter could not be made, with the reason.
    case filter(String)

    public var errorDescription: String? {
        switch self {
        case .notHereYet: "This is not on this Mac yet. It will appear when the Marfa has finished filling it."
        case .binNeedsMarfa: "The bin is kept on your Marfa, so it can only be shown while you are connected to it."
        case .filter(let reason): "The list could not be narrowed: \(reason)"
        }
    }

    /// The error a failed read is shown as: the ones the data layer words itself, and the rest unchanged.
    static func shown(_ error: any Error) -> any Error {
        guard let error = error as? MarfaError else { return error }
        return error.isHydrationNeeded ? DataError.notHereYet : error
    }
}

/// How a ``Place`` is read from the copy.
enum PlaceReading: Equatable {
    /// Items the copy lists by these filters, read a window at a time.
    case items(ListFilters)
    /// The items of a saved view, read a page at a time.
    case view(String)
    /// The server's bin, read a page at a time online.
    case bin
    /// A search for these words, best match first.
    case search(String, SearchFilters)
    /// A place that is not a list.
    case none

    /// How `place` is read, narrowed by what the person chose.
    ///
    /// A place fixes what it is about, and the narrowing fills in the rest: a tier place keeps its tier, a type place its
    /// type, and a tag or a collection adds to the narrowing's own.
    static func reading(of place: Place, narrowedBy narrowing: ListFilters) throws(DataError) -> PlaceReading {
        var filters = narrowing
        switch place {
        case .home, .allItems:
            break
        case .library:
            filters.tier = .library
        case .feed:
            filters.tier = .feed
        case .type(let id):
            filters.types = [id]
        case .tag(let tag):
            if !filters.tags.contains(tag) { filters.tags.append(tag) }
        case .collection(let id):
            filters.filter = try membersFilter(of: id, with: narrowing.filter)
        case .view(let id):
            return .view(id)
        case .bin:
            return .bin
        case .search(let text):
            return .search(text, SearchFilters(narrowing: filters))
        case .yourMarfa:
            return .none
        }
        return .items(filters)
    }

    /// The filter text that selects the members of the collection `id`, and also `other` where one is given.
    static func membersFilter(of id: String, with other: String?) throws(DataError) -> String {
        let member = FilterNode.condition(
            FilterCondition(field: .edge(type: "in-collection", direction: .outbound), operator: .eq, value: .text(id)))
        do {
            var expression = FilterExpression(join: .all, conditions: [member])
            if let other {
                let narrowing = try FilterExpression(decoding: other)
                switch narrowing.join {
                case .all:
                    expression.conditions += narrowing.conditions
                case .any:
                    if narrowing.conditions.contains(where: { if case .group = $0 { true } else { false } }) {
                        throw DataError.filter("a filter that joins groups cannot be combined with a collection.")
                    }
                    expression.conditions.append(.group(narrowing))
                }
            }
            return try expression.encoded()
        } catch let error as DataError {
            throw error
        } catch {
            throw .filter(Connection.reason(for: error))
        }
    }
}

extension SearchFilters {
    /// The search narrowing that matches a listing's.
    init(narrowing filters: ListFilters) {
        self.init(
            types: filters.types, states: filters.states, allStates: filters.allStates, tier: filters.tier,
            tags: filters.tags, occurredAfter: filters.occurredAfter, occurredBefore: filters.occurredBefore,
            filter: filters.filter, beneath: filters.beneath)
    }
}
