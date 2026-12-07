import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI

/// The item's properties in the panel, each changed where it stands.
///
/// A row shows the value as words; choosing it opens the system control for the property's kind. A property with no
/// value is shown only after Show Empty Properties, or while it is being changed.
struct PropertiesSection: View {
    let itemID: String
    let version: Int64
    let lineage: [String]
    let rows: [ItemProperties.Row]
    /// What changes a property, or `nil` where the panel only shows them, as for an item in the Bin.
    let model: PropertyEditModel?
    /// Reads the item again after a property was saved.
    let reload: @MainActor () async -> Void
    @State private var showsEmpty = false

    var body: some View {
        let filled = rows.filter { $0.text != nil }
        let shown = showsEmpty ? rows : filled
        let hasEmpty = filled.count < rows.count
        PanelProperties(count: filled.count, showsEmpty: hasEmpty ? $showsEmpty : nil) {
            ForEach(shown) { row in
                PropertyRowView(
                    itemID: itemID, version: version, lineage: lineage, row: row, model: model, reload: reload)
            }
            // A property being changed stays drawn when the switch is off.
            if !showsEmpty, let model, let draft = model.draft, draft.itemID == itemID,
                let row = rows.first(where: { $0.name == draft.name && $0.text == nil })
            {
                PropertyRowView(
                    itemID: itemID, version: version, lineage: lineage, row: row, model: model, reload: reload)
            }
        }
    }
}

/// One property: its value as words, or the control while it is being changed.
struct PropertyRowView: View {
    let itemID: String
    let version: Int64
    let lineage: [String]
    let row: ItemProperties.Row
    let model: PropertyEditModel?
    let reload: @MainActor () async -> Void

    var body: some View {
        if let model, let draft = model.draft(of: itemID, row.name) {
            PanelPropertyRow(
                Text(verbatim: row.label), problem: model.problem.map { Text(verbatim: $0) },
                onClear: { Task { await model.clear() } }, canClear: !draft.field.required,
                value: {
                    PropertyControl(
                        model: model, draft: draft,
                        choiceWords: { ItemProperties.choiceWords($0, of: row.name, for: lineage) })
                })
        } else {
            PanelPropertyRow(Text(verbatim: row.label)) {
                PanelPropertyValue(valueWords, onEdit: edit)
            }
        }
    }

    private var valueWords: Text {
        guard let text = row.text else {
            return Text(verbatim: Words.noValue).foregroundStyle(DesignColor.textSecondary)
        }
        guard let note = row.note else { return Text(verbatim: text) }
        var value = AttributedString(text)
        var quiet = AttributedString(" \(note)")
        quiet.foregroundColor = DesignColor.textSecondary
        value.append(quiet)
        return Text(value)
    }

    private var edit: (@MainActor () -> Void)? {
        guard let model, let field = row.field else { return nil }
        let lineage = lineage
        let name = row.name
        let reload = reload
        return {
            Task {
                await model.begin(
                    itemID: itemID, name: name, label: row.label, field: field, value: row.value, version: version,
                    words: { ItemProperties.display($0, of: name, for: lineage) }, saved: reload)
            }
        }
    }
}

/// The system control for the kind of the property being changed.
///
/// Return saves a typed value, Escape puts it back, and leaving the field saves it. A choice or a switch saves as soon
/// as it is changed, since nothing is left to finish.
struct PropertyControl: View {
    let model: PropertyEditModel
    let draft: PropertyEditModel.Draft
    let choiceWords: (String) -> String
    @FocusState private var isFocused: Bool

    var body: some View {
        let label = Text(verbatim: draft.label)
        Group {
            switch draft.field.kind {
            case .text, .number, .url, .email:
                BoxedTextField(label, text: text)
            case .date:
                DatePicker(selection: date, displayedComponents: .date) { label }
                    .datePickerStyle(.field)
                    .labelsHidden()
            case .dateTime:
                DatePicker(selection: date, displayedComponents: [.date, .hourAndMinute]) { label }
                    .datePickerStyle(.field)
                    .labelsHidden()
            case .choice(let choices):
                PopUp(label, selection: word, width: .full) {
                    Text(DesignWords.choose).tag("")
                    ForEach(choices) { choice in
                        Text(verbatim: choiceWords(choice.value)).tag(choice.value)
                    }
                    if case .text(let now) = draft.entry, !now.isEmpty, !choices.contains(where: { $0.value == now }) {
                        Text(verbatim: now).tag(now)
                    }
                }
            case .boolean:
                Toggle(isOn: flag) { label }
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
        }
        .focused($isFocused)
        .onSubmit { Task { await model.commit() } }
        .onKeyPress(.return) {
            guard draft.field.kind == .date || draft.field.kind == .dateTime else { return .ignored }
            Task { await model.commit() }
            return .handled
        }
        .onExitCommand { model.cancel() }
        .onAppear {
            if draft.field.kind.isTyped || draft.field.kind == .date || draft.field.kind == .dateTime {
                isFocused = true
            }
        }
        .onChange(of: isFocused) { was, now in
            if was, !now { Task { await model.commit() } }
        }
    }

    private var text: Binding<String> {
        Binding(
            get: { if case .text(let text) = draft.entry { text } else { "" } },
            set: { model.set(.text($0)) })
    }

    private var date: Binding<Date> {
        Binding(
            get: { if case .date(let date) = draft.entry { date } else { .now } },
            set: { model.set(.date($0)) })
    }

    private var word: Binding<String> {
        Binding(
            get: { if case .text(let word) = draft.entry { word } else { "" } },
            set: { word in
                model.set(.text(word))
                Task { await model.commit() }
            })
    }

    private var flag: Binding<Bool> {
        Binding(
            get: { if case .flag(let flag) = draft.entry { flag } else { false } },
            set: { flag in
                model.set(.flag(flag))
                Task { await model.commit() }
            })
    }
}
