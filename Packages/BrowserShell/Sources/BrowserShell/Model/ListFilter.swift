import BrowserCore
import Foundation

/// One condition a list is filtered by beyond its types: a field, whether it is or is not a value, and the value.
public struct FilterCondition: Hashable, Sendable, Codable, Identifiable {
    /// What a condition tests.
    public enum Field: String, Hashable, Sendable, Codable, CaseIterable {
        case tier
        case tag
        case type

        /// Whether the field can be tested for a value it is not.
        ///
        /// A tag is tested with `contains`, which Marfa's filters cannot turn round.
        var canBeNegated: Bool { self != .tag }
    }

    public var id: UUID
    public var field: Field
    /// Whether the item must not have the value.
    public var isNegated: Bool
    public var value: String

    public init(id: UUID = UUID(), field: Field, isNegated: Bool = false, value: String) {
        self.id = id
        self.field = field
        self.isNegated = isNegated && field.canBeNegated
        self.value = value
    }

    /// The condition in Marfa's filter language, or `nil` when the value cannot be quoted or is empty.
    var filterText: String? {
        guard !value.isEmpty else { return nil }
        switch field {
        case .tier: return FilterText.condition("tier", isNegated ? "neq" : "eq", value)
        case .tag: return FilterText.condition("tags", "contains", value)
        case .type: return FilterText.condition("type", isNegated ? "neq" : "eq", value)
        }
    }

    /// The conditions joined, all of them or any one, or `nil` when there is none to join.
    ///
    /// Conditions joined by `OR` are grouped, so the text can stand beside another condition joined by `AND`.
    static func joined(_ conditions: [FilterCondition], any: Bool) -> String? {
        let parts = conditions.compactMap(\.filterText)
        guard !parts.isEmpty else { return nil }
        if parts.count == 1 { return parts[0] }
        return any ? "(" + parts.joined(separator: " OR ") + ")" : parts.joined(separator: " AND ")
    }
}

/// What the filter editor holds while it is open: every filter of the list as one condition each.
///
/// It reads the list's tier and tags as conditions too, and gives them back as the tier and tags when every condition
/// must hold, so the list keeps asking Marfa for them the plain way.
struct FilterDraft: Equatable {
    /// The most conditions a list is filtered by, which is Marfa's limit for one filter.
    static let mostConditions = 10

    var conditions: [FilterCondition]
    var matchesAny: Bool

    init(_ narrowing: ListNarrowing) {
        var conditions: [FilterCondition] = []
        if let tier = narrowing.tier { conditions.append(FilterCondition(field: .tier, value: tier.rawValue)) }
        conditions += narrowing.tags.map { FilterCondition(field: .tag, value: $0) }
        conditions += narrowing.conditions
        self.conditions = conditions
        matchesAny = narrowing.matchesAny
    }

    var canAdd: Bool { conditions.count < Self.mostConditions }

    mutating func add(_ field: FilterCondition.Field = .tag) {
        guard canAdd else { return }
        conditions.append(FilterCondition(field: field, value: ""))
    }

    mutating func remove(_ id: FilterCondition.ID) {
        conditions.removeAll { $0.id == id }
    }

    /// Whether this draft differs from `previous` only in the text of values, so each keystroke need not start a query.
    func isTyping(since previous: FilterDraft) -> Bool {
        guard self != previous, matchesAny == previous.matchesAny, conditions.count == previous.conditions.count else {
            return false
        }
        return zip(conditions, previous.conditions).allSatisfy {
            $0.id == $1.id && $0.field == $1.field && $0.isNegated == $1.isNegated
        }
    }

    /// `narrowing` with this draft's filters in place of its own; its types, order and archived items stay.
    func applied(to narrowing: ListNarrowing) -> ListNarrowing {
        var result = narrowing
        let usable = conditions.filter { !$0.value.isEmpty }
        result.tier = nil
        result.tags = []
        result.conditions = []
        result.matchesAny = matchesAny && usable.count > 1
        guard !result.matchesAny else {
            result.conditions = usable
            return result
        }
        for condition in usable {
            if condition.field == .tier, !condition.isNegated, result.tier == nil,
                let tier = TierChoice(rawValue: condition.value)
            {
                result.tier = tier
            } else if condition.field == .tag {
                if !result.tags.contains(condition.value) { result.tags.append(condition.value) }
            } else {
                result.conditions.append(condition)
            }
        }
        return result
    }
}
