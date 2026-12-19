import Foundation

/// One condition a list is filtered by beyond its types: a field, whether it is or is not a value, and the value.
public struct FilterCondition: Hashable, Sendable, Codable, Identifiable {
    /// What a condition tests.
    public enum Field: String, Hashable, Sendable, Codable, CaseIterable {
        case tier
        case tag
        case type
        /// Attached items and comments, which a place that leaves them out by default lists when this is shown.
        case part

        /// Whether the field can be tested for a value it is not.
        ///
        /// A tag is tested with `contains`, which Marfa's filters cannot turn round, and parts are only ever shown.
        var canBeNegated: Bool { self != .tag && self != .part }
    }

    /// The one value of ``Field/part``: attached items and comments are shown.
    static let partsShown = "shown"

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

    /// The condition in Marfa's filter language, or `nil` when the value cannot be quoted or is empty, and for parts,
    /// which the list's narrowing holds as ``ListNarrowing/showsParts``.
    var filterText: String? {
        guard !value.isEmpty else { return nil }
        switch field {
        case .tier: return FilterText.condition("tier", isNegated ? "neq" : "eq", value)
        case .tag: return FilterText.condition("tags", "contains", value)
        case .type: return FilterText.condition("type", isNegated ? "neq" : "eq", value)
        case .part: return nil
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
/// must hold, so the list keeps asking Marfa for them the plain way. Where the place leaves attached items and comments
/// out by default, showing them is a condition too, which is given back as ``ListNarrowing/showsParts`` whatever the
/// match: Match Any never joins it with the other conditions.
struct FilterDraft: Equatable {
    /// The most conditions a list is filtered by, which is Marfa's limit for one filter.
    static let mostConditions = 10

    var conditions: [FilterCondition]
    var matchesAny: Bool
    /// Whether the place leaves attached items and comments out by default, so the editor offers to show them.
    let offersParts: Bool

    init(_ narrowing: ListNarrowing, offersParts: Bool = false) {
        var conditions: [FilterCondition] = []
        if offersParts, narrowing.showsParts {
            conditions.append(FilterCondition(field: .part, value: FilterCondition.partsShown))
        }
        if let tier = narrowing.tier { conditions.append(FilterCondition(field: .tier, value: tier.rawValue)) }
        conditions += narrowing.tags.map { FilterCondition(field: .tag, value: $0) }
        conditions += narrowing.conditions
        self.conditions = conditions
        matchesAny = narrowing.matchesAny
        self.offersParts = offersParts
    }

    /// Whether the draft shows attached items and comments.
    private var showsParts: Bool { conditions.contains { $0.field == .part } }

    /// The most conditions the draft holds: Marfa's limit, less the one that leaves parts out while it applies.
    var conditionLimit: Int { Self.mostConditions - (offersParts && !showsParts ? 1 : 0) }

    var canAdd: Bool { conditions.count < conditionLimit }

    /// Whether every condition has its value, so none still reads Choose.
    var isComplete: Bool { conditions.allSatisfy { !$0.value.isEmpty } }

    mutating func add(_ field: FilterCondition.Field = .tag) {
        guard canAdd else { return }
        conditions.append(FilterCondition(field: field, value: ""))
    }

    mutating func remove(_ id: FilterCondition.ID) {
        conditions.removeAll { $0.id == id }
    }

    /// The fields the condition with `id` can be on.
    ///
    /// Parts are offered once, and only where the place leaves them out. The condition that shows them stays one while
    /// the draft is at Marfa's limit, since leaving them out again would take one condition more.
    func fields(for id: FilterCondition.ID) -> [FilterCondition.Field] {
        let isPart = conditions.first { $0.id == id }?.field == .part
        if isPart, conditions.count >= Self.mostConditions { return [.part] }
        return FilterCondition.Field.allCases.filter { $0 != .part || (offersParts && (isPart || !showsParts)) }
    }

    /// Puts the condition with `id` on `field`, with no value, or shown for parts, which have no other.
    mutating func change(_ id: FilterCondition.ID, to field: FilterCondition.Field) {
        guard let index = conditions.firstIndex(where: { $0.id == id }), fields(for: id).contains(field) else { return }
        let value = field == .part ? FilterCondition.partsShown : ""
        conditions[index] = FilterCondition(id: id, field: field, value: value)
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
        let usable = conditions.filter { !$0.value.isEmpty && $0.field != .part }
        result.showsParts = offersParts && showsParts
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
