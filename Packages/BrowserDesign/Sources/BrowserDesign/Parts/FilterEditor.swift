import SwiftUI

/// Whether an item must meet all of a view's conditions or any of them.
public enum FilterMatch: Sendable, CaseIterable {
    case all, any

    /// The word in the pop-up.
    public var name: Words { self == .all ? .filterAll : .filterAny }
}

/// How a condition compares a field with its value, always in words and never as a symbol.
public enum FilterOperator: Sendable, CaseIterable {
    case `is`, isNot, contains, isBefore, isAfter, isEmpty

    /// The words in the pop-up.
    public var name: Words {
        switch self {
        case .is: .filterIs
        case .isNot: .filterIsNot
        case .contains: .filterContains
        case .isBefore: .filterIsBefore
        case .isAfter: .filterIsAfter
        case .isEmpty: .filterIsEmpty
        }
    }
}

/// One condition's controls in the filter editor: what to filter on, how, and the value.
///
/// The first pop-up is 120 wide and the second 108, so the columns line up from one row to the next. The value's
/// control takes the room that is left, so give it `maxWidth: .infinity`. Choose it by the field's kind: a pop-up for
/// a choice, a status, a tier, a source or a type; a ``BoxedTextField`` for words or a number; a date picker for a
/// date.
public struct FilterConditionRow<Field: Hashable, FieldOptions: View, Value: View>: View {
    private let field: Binding<Field>
    private let how: Binding<FilterOperator>
    private let operators: [FilterOperator]
    private let fieldOptions: FieldOptions
    private let value: Value

    /// Creates a condition.
    ///
    /// - Parameters:
    ///   - field: What the condition filters on.
    ///   - how: How the condition compares it.
    ///   - operators: The comparisons the field takes, which is all of them by default.
    ///   - fieldOptions: One tagged view for each field.
    ///   - value: The value's control.
    public init(
        field: Binding<Field>, how: Binding<FilterOperator>, operators: [FilterOperator] = FilterOperator.allCases,
        @ViewBuilder fieldOptions: () -> FieldOptions, @ViewBuilder value: () -> Value
    ) {
        self.field = field
        self.how = how
        self.operators = operators
        self.fieldOptions = fieldOptions()
        self.value = value()
    }

    public var body: some View {
        HStack(spacing: Spacing.step6) {
            PopUp(Text(Words.filterField), selection: field, width: .fixed(PartSize.filterField)) { fieldOptions }
            PopUp(Text(Words.filterCondition), selection: how, width: .fixed(PartSize.filterOperator)) {
                ForEach(operators, id: \.self) { Text($0.name).tag($0) }
            }
            value
                .frame(maxWidth: .infinity)
        }
    }
}

/// Where a filter editor is shown.
public enum FilterEditorPlacement: Sendable {
    /// The popover behind the + in a list's filter row: 440 wide, its parts 12 in.
    case popover
    /// A sheet, such as New View: as wide as the sheet's content, on the sheet's own edge.
    case sheet
}

/// The popover behind the + in a list's filter row, or the conditions of a sheet: one condition to a row, and Add
/// Condition in its foot.
///
/// Its parts are 8 apart. In a popover it is 440 wide and 12 in: show it with the system's own `popover`, which draws
/// the ground, the corners and the shadow; this is its content. In a sheet it takes the sheet's width and edge. From two
/// conditions a first line reads "Match All of these", with a pop-up for All or Any, 26 high, on the same edge as the
/// conditions. In a popover, Remove is unavailable on the only condition, since the filter row's token removes it; in a
/// sheet, the last condition can go too, and a view with none holds every item. At the limit, which is ten, as many as a
/// view takes, unless the caller gives a lower one, Add Condition is unavailable. In a popover, changes apply as they are made, so there is no Apply button;
/// when the popover closes, each condition is a token in the filter row.
public struct FilterEditor<Condition: Identifiable, Row: View>: View {
    private let match: Binding<FilterMatch>
    private let conditions: [Condition]
    private let placement: FilterEditorPlacement
    private let limit: Int
    private let onAdd: @MainActor () -> Void
    private let onRemove: @MainActor (Condition.ID) -> Void
    private let row: (Condition) -> Row

    /// Creates the editor.
    ///
    /// - Parameters:
    ///   - match: Whether items must meet all of the conditions or any.
    ///   - conditions: The conditions, in order.
    ///   - placement: Where the editor is shown.
    ///   - limit: The most conditions the editor holds.
    ///   - onAdd: Adds a condition.
    ///   - onRemove: Removes the condition with the ID.
    ///   - row: One condition's controls, as a ``FilterConditionRow``.
    public init(
        match: Binding<FilterMatch>, conditions: [Condition], placement: FilterEditorPlacement = .popover,
        limit: Int = PartSize.filterConditionLimit, onAdd: @escaping @MainActor () -> Void,
        onRemove: @escaping @MainActor (Condition.ID) -> Void,
        @ViewBuilder row: @escaping (Condition) -> Row
    ) {
        self.match = match
        self.conditions = conditions
        self.placement = placement
        self.limit = limit
        self.onAdd = onAdd
        self.onRemove = onRemove
        self.row = row
    }

    /// Whether the line that asks for all or any shows, which it does from two conditions.
    static func showsMatch(count: Int) -> Bool { count >= 2 }

    /// Whether a condition can be removed: in a sheet always, and in a popover not while it is the only one.
    static func canRemove(count: Int, in placement: FilterEditorPlacement) -> Bool {
        placement == .sheet || count > 1
    }

    /// Whether a condition can be added, which it cannot at the limit.
    static func canAdd(count: Int, limit: Int = PartSize.filterConditionLimit) -> Bool { count < limit }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step8) {
            if FilterEditor.showsMatch(count: conditions.count) {
                HStack(spacing: Spacing.step8) {
                    Text(Words.filterMatch).foregroundStyle(DesignColor.textSecondary)
                    PopUp(Text(Words.filterMatch), selection: match) {
                        ForEach(FilterMatch.allCases, id: \.self) { choice in
                            Text(choice.name).tag(choice)
                        }
                    }
                    Text(Words.filterOfThese).foregroundStyle(DesignColor.textSecondary)
                }
                .scaledFrame(height: PartSize.value)
            }
            ForEach(conditions) { condition in
                HStack(spacing: Spacing.step6) {
                    row(condition)
                    IconButton(.minus, .remove, size: .small, action: { onRemove(condition.id) })
                        .disabled(!FilterEditor.canRemove(count: conditions.count, in: placement))
                }
            }
            HStack(spacing: Spacing.step8) {
                CommandButton(.plain, isSmall: true, minimumWidth: 0, action: onAdd) {
                    Label(.addCondition, symbol: .plus)
                }
                .disabled(!FilterEditor.canAdd(count: conditions.count, limit: limit))
            }
            .padding(.top, Spacing.step4)
        }
        .textStyle(.body)
        .foregroundStyle(DesignColor.text)
        .placed(placement)
    }
}

extension View {
    /// The room round a filter editor where it is shown.
    @ViewBuilder fileprivate func placed(_ placement: FilterEditorPlacement) -> some View {
        switch placement {
        case .popover: padding(Spacing.step12).scaledFrame(width: PartSize.filterEditor, alignment: .leading)
        case .sheet: frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

#if DEBUG
// periphery:ignore - its @State is read only through its `$` binding, which Periphery does not count
struct FilterEditorGallery: View {
    struct Sample: Identifiable {
        var id: Int
        var field: Words
        var how: FilterOperator
        var value: String
        var isChoice: Bool

        static let fields: [Words] = [.groupTag, .groupSource, .groupStatus, .groupType]
    }

    @State private var match = FilterMatch.all
    @State private var typed = "travel"

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.step24) {
            editor(samples: [Sample(id: 1, field: .groupTag, how: .is, value: "", isChoice: false)])
            editor(samples: [
                Sample(id: 1, field: .groupTag, how: .is, value: "", isChoice: false),
                Sample(id: 2, field: .groupSource, how: .isNot, value: "Marfa Browser", isChoice: true),
                Sample(id: 3, field: .groupStatus, how: .is, value: "In Progress", isChoice: true),
            ])
            editor(
                samples: (1...10).map {
                    Sample(id: $0, field: .groupType, how: .contains, value: "Notes", isChoice: true)
                })
            SheetForm(
                Text(verbatim: "New View"),
                content: {
                    conditions(
                        samples: [
                            Sample(id: 1, field: .groupTag, how: .is, value: "", isChoice: false),
                            Sample(id: 2, field: .groupType, how: .isNot, value: "Notes", isChoice: true),
                        ], placement: .sheet)
                },
                foot: {
                    CommandButton(.cancel, action: nothing)
                    CommandButton(.done, .main, action: nothing)
                })
        }
        .padding(Spacing.step24)
        .background(DesignColor.desk)
    }

    private func editor(samples: [Sample]) -> some View {
        conditions(samples: samples, placement: .popover)
            .surface(DesignColor.panel, in: RoundedRectangle(cornerRadius: Radius.float), shadow: .float)
    }

    private func conditions(samples: [Sample], placement: FilterEditorPlacement) -> some View {
        FilterEditor(match: $match, conditions: samples, placement: placement, onAdd: nothing, onRemove: keep) {
            sample in
            FilterConditionRow(field: .constant(sample.field), how: .constant(sample.how)) {
                ForEach(Sample.fields, id: \.self) { Text($0).tag($0) }
            } value: {
                if sample.isChoice {
                    PopUp(Text(Words.filterField), selection: .constant(sample.value), width: .full) {
                        Text(sample.value).tag(sample.value)
                    }
                } else {
                    BoxedTextField(Text(Words.search), text: $typed)
                }
            }
        }
    }

    private func keep(_: Sample.ID) {}
}

#Preview("Light") {
    FilterEditorGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    FilterEditorGallery().preferredColorScheme(.dark)
}
#endif
