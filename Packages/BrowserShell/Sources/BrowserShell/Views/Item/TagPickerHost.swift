import BrowserCore
import BrowserDesign
import SwiftUI

/// The tag picker for one item, shown in a popover from the panel's Tags.
struct TagPickerHost: View {
    let itemID: String
    let editing: PanelEditing
    @State private var model: TagPickerModel

    init(itemID: String, editing: PanelEditing, have: [String]) {
        self.itemID = itemID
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
struct TagPickerHostView: View {
    let model: TagPickerModel

    var body: some View {
        @Bindable var model = model
        TagPicker(
            placeholder: Text(verbatim: Words.searchOrAddTag), query: $model.query, rows: model.rows,
            highlighted: model.highlighted, newWords: { Text(verbatim: Words.addAsNewTag($0)) },
            showAllWords: Text(verbatim: Words.showAllTags),
            problem: (model.problem ?? model.nameProblem).map { Text(verbatim: $0) },
            onChoose: { row in Task { await model.choose(row) } }, onMove: { model.move($0) },
            onReturn: { Task { await model.returnKey() } }
        )
    }
}
