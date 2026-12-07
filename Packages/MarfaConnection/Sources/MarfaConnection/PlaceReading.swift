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
        case .notHereYet: Words.dataNotHereYet.string
        case .binNeedsMarfa: Words.dataBinNeedsMarfa.string
        case .filter(let reason): Words.dataFilter(reason)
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
        return try filter(all: [member], with: other)
    }

    /// The filter text that selects what every one of `conditions` selects, and also `other` where one is given.
    static func filter(all conditions: [FilterNode], with other: String?) throws(DataError) -> String {
        do {
            var expression = FilterExpression(join: .all, conditions: conditions)
            if let other {
                let narrowing = try FilterExpression(decoding: other)
                switch narrowing.join {
                case .all:
                    expression.conditions += narrowing.conditions
                case .any:
                    if narrowing.conditions.contains(where: { if case .group = $0 { true } else { false } }) {
                        throw DataError.filter(Words.dataFilterGroups.string)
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
