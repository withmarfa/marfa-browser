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
    let itemType: String
    let itemName: String
    let version: Int64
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
                    itemID: itemID, itemType: itemType, itemName: itemName, version: version,
                    row: row, model: model,
                    reload: reload)
            }
            // A property being changed stays drawn when the switch is off.
            if !showsEmpty, let model, let draft = model.draft, draft.itemID == itemID,
                let row = rows.first(where: { $0.name == draft.name && $0.text == nil })
            {
                PropertyRowView(
                    itemID: itemID, itemType: itemType, itemName: itemName, version: version,
                    row: row, model: model,
                    reload: reload)
            }
        }
    }
}

/// One property: its value as words, or the control while it is being changed.
struct PropertyRowView: View {
    let itemID: String
    let itemType: String
    let itemName: String
    let version: Int64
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
                        choiceWords: { ItemProperties.choiceWords($0, of: row.name) })
                })
        } else {
            PanelPropertyRow(Text(verbatim: row.label)) {
                PanelPropertyValue(
                    valueWords, name: row.label, isEmpty: row.text == nil, link: row.link, onEdit: edit)
            }
        }
    }

    private var valueWords: Text {
        guard let text = row.text else {
            return Text(verbatim: edit == nil ? Words.noValueReadOnly.string : Words.noValue.string)
                .foregroundStyle(DesignColor.textSecondary)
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
        let property = row.property
        let name = row.name
        let reload = reload
        return {
            Task {
                await model.begin(
                    itemID: itemID, itemType: itemType, itemName: itemName, name: name, label: row.label, field: field,
                    value: row.value,
                    version: version, words: { ItemProperties.display($0, of: property) }, saved: reload)
            }
        }
    }
}

/// The system control for the kind of the property being changed.
///
/// Return saves a typed value, Escape puts it back, and leaving the field saves what the person changed. A choice or a switch saves as soon
/// as it is changed, since nothing is left to finish; after a conflict, Send Again beside it writes it again. A date of
/// a date-and-time field can be a day alone, with Add Time and Remove Time between the two.
struct PropertyControl: View {
    let model: PropertyEditModel
    let draft: PropertyEditModel.Draft
    let choiceWords: (String) -> String

    var body: some View {
        HStack(spacing: Spacing.step8) {
            PropertyInput(
                label: draft.label, kind: draft.field.kind, entry: draft.entry,
                placeholder: Text(verbatim: draft.label),
                choiceWords: choiceWords, takesFocus: true,
                set: { model.set($0) }, submit: { Task { await model.commit() } },
                chose: { Task { await model.commit() } }, cancel: { model.cancel() },
                leftField: { Task { await model.flush() } })
            // A pop-up or a switch has no Return to send its value again after a conflict.
            if model.problem != nil, !draft.field.kind.isTyped, draft.entry.hasTime == nil {
                Button(DesignWords.sendAgain.string) { Task { await model.commit() } }
                    .controlSize(.small)
            }
        }
    }
}

/// The changes that could not be saved after their control went, each with why and what can be done with it.
///
/// The value is shown as typed, so nothing typed is out of reach: Try Again saves it at the version now known, Copy
/// Value puts it on the pasteboard, and Discard lets it go.
struct SetAsideNotices: View {
    let changes: SetAsideChanges

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step8) {
            ForEach(changes.items) { aside in
                Notices {
                    Notice(
                        Text(verbatim: Words.propertyNotSaved(aside.draft.label, aside.draft.itemName)),
                        detail: Text(verbatim: aside.problem), actionTitle: Text(DesignWords.tryAgain),
                        onAction: { Task { await changes.retry(aside.id) } })
                }
                HStack(spacing: Spacing.step8) {
                    Text(verbatim: changes.copyText(of: aside.id) ?? "")
                        .lineLimit(2)
                        .textSelection(.enabled)
                        .foregroundStyle(DesignColor.textSecondary)
                    Spacer(minLength: 0)
                    Button(Words.copyValue.string) { Pasteboard.copy(changes.copyText(of: aside.id) ?? "") }
                    Button(Words.discard.string) { changes.discard(aside.id) }
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
            }
        }
    }
}
