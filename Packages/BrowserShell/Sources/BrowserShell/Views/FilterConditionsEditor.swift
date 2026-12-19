import BrowserCore
import BrowserDesign
import SwiftUI

/// The values a filter's field can take, and their names.
@MainActor
enum FilterValues {
    static func choices(_ field: FilterCondition.Field, catalog: MarfaCatalog) -> [(value: String, name: String)] {
        switch field {
        case .tier: TierChoice.allCases.map { ($0.rawValue, RowText.tier($0.tier) ?? $0.rawValue) }
        case .tag: catalog.tags.map { ($0.name, $0.name) }
        case .type: catalog.typeNames.byShownPlural(catalog.types).map { ($0.id, catalog.typeNames.shownPlural($0.id)) }
        case .part: [(FilterCondition.partsShown, Words.partsShown.string)]
        }
    }

    static func name(_ condition: FilterCondition, catalog: MarfaCatalog) -> String {
        let named = choices(condition.field, catalog: catalog).first { $0.value == condition.value }?.name
        return named ?? condition.value
    }
}

extension FilterDraft {
    /// Whether a changed value is typed into a field, not picked from a menu, so it waits for a pause before it applies.
    @MainActor
    func typesFreely(since previous: FilterDraft, catalog: MarfaCatalog) -> Bool {
        conditions.contains { condition in
            previous.conditions.first { $0.id == condition.id }?.value != condition.value
                && FilterValues.choices(condition.field, catalog: catalog).isEmpty
        }
    }
}

/// All or any of up to ten conditions on the tier, tags and type, as a list's filter popover and New View edit them,
/// and in a list that leaves them out, whether attached items and comments show.
struct FilterConditionsEditor: View {
    @Binding var draft: FilterDraft
    let catalog: MarfaCatalog
    var placement = FilterEditorPlacement.popover

    var body: some View {
        FilterEditor(
            match: match, conditions: draft.conditions, placement: placement, limit: draft.conditionLimit, onAdd: add,
            onRemove: remove
        ) { condition in
            FilterConditionRow(
                field: field(condition.id), how: operation(condition.id),
                operators: condition.field.canBeNegated ? [.is, .isNot] : [.is]
            ) {
                ForEach(draft.fields(for: condition.id), id: \.self) { field in
                    Text(verbatim: Words.filterField(field)).tag(field)
                }
            } value: {
                value(condition)
            }
        }
    }

    @ViewBuilder private func value(_ condition: FilterCondition) -> some View {
        let choices = FilterValues.choices(condition.field, catalog: catalog)
        if choices.isEmpty {
            BoxedTextField(Text(Words.filterValue.string), text: text(condition.id))
        } else {
            PopUp(Text(Words.filterValue.string), selection: text(condition.id), width: .full) {
                if condition.value.isEmpty { Text(DesignWords.choose).tag("") }
                ForEach(choices, id: \.value) { choice in
                    Text(verbatim: choice.name).tag(choice.value)
                }
            }
        }
    }

    private var match: Binding<FilterMatch> {
        Binding(get: { draft.matchesAny ? .any : .all }, set: { draft.matchesAny = $0 == .any })
    }

    private func add() { draft.add() }

    private func remove(_ id: FilterCondition.ID) { draft.remove(id) }

    private func index(_ id: FilterCondition.ID) -> Int? { draft.conditions.firstIndex { $0.id == id } }

    private func field(_ id: FilterCondition.ID) -> Binding<FilterCondition.Field> {
        Binding(
            get: { index(id).map { draft.conditions[$0].field } ?? .tag },
            set: { draft.change(id, to: $0) })
    }

    private func operation(_ id: FilterCondition.ID) -> Binding<BrowserDesign.FilterOperator> {
        Binding(
            get: { index(id).map { draft.conditions[$0].isNegated ? .isNot : .is } ?? .is },
            set: { operation in
                guard let index = index(id) else { return }
                let condition = draft.conditions[index]
                draft.conditions[index] = FilterCondition(
                    id: id, field: condition.field, isNegated: operation == .isNot, value: condition.value)
            })
    }

    private func text(_ id: FilterCondition.ID) -> Binding<String> {
        Binding(
            get: { index(id).map { draft.conditions[$0].value } ?? "" },
            set: { value in
                guard let index = index(id) else { return }
                draft.conditions[index].value = value
            })
    }
}
