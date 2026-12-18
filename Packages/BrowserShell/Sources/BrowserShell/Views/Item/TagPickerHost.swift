import BrowserCore
import BrowserDesign
import SwiftUI

/// The tag picker for one item, shown in a popover from the panel's Tags.
struct TagPickerHost: View {
    let editing: PanelEditing
    @State private var model: TagPickerModel

    init(itemID: String, editing: PanelEditing, have: [String]) {
        self.editing = editing
        _model = State(
            initialValue: TagPickerModel(
                itemID: itemID, have: have, use: [], unsaved: editing.unsaved,
                setTag: { tag, on in await editing.setTag(itemID, tag, on) }))
    }

    var body: some View {
        TagPickerHostView(model: model)
            .task { model.update(use: await editing.loadTags(), have: Array(model.have)) }
            .onDisappear { model.disappear() }
    }
}

/// The tag picker part over its model.
///
/// Return with nothing typed and no row moved to ends the popover or sheet the picker is in, as Done does.
struct TagPickerHostView: View {
    let model: TagPickerModel
    var placement = TagPicker.Placement.popover
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var model = model
        TagPicker(
            placeholder: Text(verbatim: Words.searchOrAddTag.string), query: $model.query, rows: model.rows,
            highlighted: model.highlighted, newWords: { Text(verbatim: Words.addAsNewTag($0)) },
            showAllWords: Text(verbatim: Words.showAllTags.string),
            problem: (model.problem ?? model.nameProblem).map { Text(verbatim: $0) },
            onChoose: { row in Task { await model.choose(row) } }, onMove: { model.move($0) },
            onReturn: { Task { await model.returnKey(finish: { dismiss() }) } }, placement: placement
        )
    }
}
