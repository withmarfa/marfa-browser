import BrowserDesign
import Marfa
import SwiftUI

/// One type: its words, its fields, its feed window, and deleting it.
///
/// The owner's own types and those an app made take changes; a type from a plugin or from Marfa shows what it is and says
/// what cannot change.
struct TypePage: View {
    let surface: OwnerSurface
    let id: String
    let back: () -> Void
    @State private var newField = NewFieldDraft()
    @State private var isConfirmingDelete = false
    @State private var feedDays: Int?

    var body: some View {
        let types = surface.models.types
        OwnerPageView(
            surface: surface, page: .types, width: .yourMarfa, hasContent: types.row(id) != nil,
            load: types.load, reload: types.reload
        ) {
            head
        } content: {
            if let row = types.row(id) {
                words(row, in: types)
                fields(row, in: types)
                feed(row, in: types)
            }
        }
        .onDisappear {
            Task { await types.saveWords(of: id) }
        }
        .alert(Words.typeDeleteTitle.string, isPresented: $isConfirmingDelete) {
            Button(Words.typeCancel.string, role: .cancel) {}
            Button(Words.typeDelete.string, role: .destructive) {
                Task { await delete() }
            }
        } message: {
            Text(verbatim: Words.typeDeleteMessage.string)
        }
    }

    private var head: some View {
        let types = surface.models.types
        let row = types.row(id)
        return MarfaHead(
            Text(verbatim: row?.title ?? id),
            crumb: [Text(Words.sectionTypes.string), Text(verbatim: row?.title ?? id)],
            count: types.count(of: id).map { Text(verbatim: "\($0)") },
            note: types.count(of: id) == nil ? nil : Text(Words.typeItems.string),
            leading: {
                if let row {
                    TypeIcon(
                        row.type.icon, family: TypesModel.family(of: row.type, in: types.rows), size: PartSize.icon)
                }
            },
            controls: {
                CommandButton(.plain, action: { back() }) {
                    Text(Words.typeBack.string)
                }
                if let row, types.canChange, row.group == .yours || row.group == .fromApps {
                    deleteControl(row, in: types)
                }
            }
        )
    }

    /// The Delete Type control.
    ///
    /// It is unavailable with a tip while items hold the type or subtypes sit under it.
    @ViewBuilder private func deleteControl(_ row: TypeRow, in types: TypesModel) -> some View {
        let blocked = Self.deleteBlock(of: row, in: types)
        CommandButton(.standard, action: { isConfirmingDelete = true }) {
            Text(Words.typeDelete.string)
        }
        .disabled(blocked != nil)
        .help(blocked.map { Text(verbatim: $0) } ?? Text(verbatim: ""))
    }

    /// Why the type cannot be deleted now, or `nil` when it can.
    static func deleteBlock(of row: TypeRow, in types: TypesModel) -> String? {
        if (types.count(of: row.id) ?? 0) > 0 { return Words.refusalTypeInUse.string }
        if TypesModel.hasSubtypes(row.id, in: types.rows) { return Words.refusalTypeHasSubtypes.string }
        return nil
    }

    private func delete() async {
        let types = surface.models.types
        _ = await types.delete(id)
        if types.row(id) == nil { back() }
    }

    // MARK: Words

    @ViewBuilder private func words(_ row: TypeRow, in types: TypesModel) -> some View {
        let editable = types.canChange && (row.group == .yours || row.group == .fromApps)
        SurfaceSection(Text(Words.typeName.string), grouped: true) {
            if editable {
                wordRow(Words.typeName.string, \.label, row: row, types: types)
                wordRow(Words.typePlural.string, \.plural, row: row, types: types)
                wordRow(Words.typeDescription.string, \.description, row: row, types: types)
            } else {
                SurfaceRow(Text(Words.typeName.string), detail: Text(verbatim: row.type.label ?? ""))
                SurfaceRow(Text(Words.typePlural.string), detail: Text(verbatim: row.type.plural))
                SurfaceRow(
                    Text(Words.typeDescription.string), detail: Text(verbatim: row.type.description ?? ""))
            }
            SurfaceRow(Text(Words.typeIdentifier.string), detail: Text(verbatim: row.id)) {
                Text(Words.typeIdentifierFixed.string)
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.textSecondary)
            }
            if let fixed = types.fixedLine(of: row) {
                SurfaceRow(Text(verbatim: fixed))
            }
        }
    }

    private func wordRow(
        _ name: String, _ field: WritableKeyPath<TypeTextDraft, String>, row: TypeRow, types: TypesModel
    ) -> some View {
        SurfaceRow(Text(verbatim: name), detail: problemText(types)) {
            BoxedTextField(
                Text(verbatim: name),
                text: Binding(
                    get: { types.draft(for: row.id)?[keyPath: field] ?? "" },
                    set: { value in
                        guard var draft = types.draft(for: row.id) else { return }
                        draft[keyPath: field] = value
                        types.drafts[row.id] = draft
                    })
            )
            .onSubmit {
                Task { await saveWords(types) }
            }
        }
    }

    /// Saves the words and keeps the result the row shows.
    ///
    /// A refused save puts the control back to what the Marfa holds and leaves the reason under the row. A conflict
    /// keeps what the owner typed, with the choice to use the current type or keep theirs.
    private func saveWords(_ types: TypesModel) async {
        _ = await types.saveWords(of: id)
        if types.conflicts[id] == nil, types.problems[id] != nil {
            types.drafts[id] = nil
        }
    }

    private func problemText(_ types: TypesModel) -> Text? {
        if types.conflicts[id] != nil {
            return Text(Words.typeConflict.string)
        }
        if let failure = types.problems[id] {
            return Text(verbatim: failure.message)
        }
        return nil
    }

    // MARK: Fields

    @ViewBuilder private func fields(_ row: TypeRow, in types: TypesModel) -> some View {
        let fields = row.type.fields
        SurfaceSection(Text(Words.typeFields.string), grouped: true) {
            if fields.isEmpty {
                SurfaceRow(Text(Words.typeNoFields.string), detail: Text(Words.typeNoFieldsDetail.string))
            } else {
                ForEach(fields, id: \.name) { field in
                    SurfaceRow(
                        Text(verbatim: field.label), detail: Text(verbatim: Words.kind(field.type)))
                }
            }
            if types.canChangeDefinitions && (row.group == .yours || row.group == .fromApps) {
                addFieldRow(row, in: types)
            }
        }
    }

    private func addFieldRow(_ row: TypeRow, in types: TypesModel) -> some View {
        SurfaceRow(Text(Words.typeAddField.string), detail: problemText(types)) {
            HStack(spacing: Spacing.step8) {
                BoxedTextField(Text(Words.typeFieldName.string), text: $newField.name)
                CommandButton(.main, action: { Task { await addField(row, in: types) } }) {
                    Text(Words.typeAdd.string)
                }
                .disabled(!newField.isValid)
            }
        }
    }

    private func addField(_ row: TypeRow, in types: TypesModel) async {
        let field = NewTypeField(
            name: newField.name, label: newField.name, kind: "string", choices: [], isRequired: false,
            isSearchable: false)
        if await types.change(row.id, [.addField(field)]) == nil {
            newField = NewFieldDraft()
        }
    }

    // MARK: Feed

    @ViewBuilder private func feed(_ row: TypeRow, in types: TypesModel) -> some View {
        SurfaceSection(Text(Words.typeFeed.string), caption: Text(Words.typeFeedKept.string)) {
            SurfaceRow(Text(Words.typeFeedBin.string)) {
                let feed = Binding<Int?>(
                    get: { feedDays },
                    set: { days in
                        feedDays = days
                        Task { await types.change(row.id, [.feedDays(days)]) }
                    })
                PopUp(Text(Words.typeFeedBin.string), selection: feed) {
                    Text(Words.typeFeedNever.string).tag(Int?.none)
                    Text(Words.typeFeed7.string).tag(Int?.some(7))
                    Text(Words.typeFeed30.string).tag(Int?.some(30))
                    Text(Words.typeFeed90.string).tag(Int?.some(90))
                }
                .disabled(!types.canChangeDefinitions || !(row.group == .yours || row.group == .fromApps))
            }
        }
    }
}

/// The field row's typed name, kept until the field is added.
struct NewFieldDraft: Hashable {
    var name = ""

    /// A field's name is a lower case letter, then letters, digits or underscores, up to 63 characters.
    var isValid: Bool { name.wholeMatch(of: /[a-z][a-z0-9_]{0,62}/) != nil }
}
