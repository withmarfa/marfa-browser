import BrowserCore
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
    /// Goes back to the list of types, from the crumb and after the type is deleted.
    let back: () -> Void
    @State private var newField = NewFieldDraft()
    @State private var isAddingField = false
    @State private var isConfirmingDelete = false
    @FocusState private var isFieldNameFocused: Bool

    var body: some View {
        let types = surface.models.types
        OwnerPageView(
            surface: surface, page: .types, width: .yourMarfa, hasContent: types.row(id) != nil,
            load: types.load, reload: types.reload
        ) {
            head
        } content: {
            if let problem = problemText(types, .delete) {
                problem.textStyle(.callout).foregroundStyle(DesignColor.textSecondary)
            }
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
            crumbAction: { back() },
            count: types.count(of: id).map { Text(verbatim: "\($0)") },
            note: types.count(of: id) == nil ? nil : Text(Words.typeItems.string),
            leading: {
                if let row {
                    TypeIcon(
                        row.type.icon, family: TypesModel.family(of: row.type, in: types.rows), size: PartSize.icon)
                }
            },
            controls: {
                CommandButton(.standard, action: { surface.navigation.go(to: .type(id)) }) {
                    Text(Words.typeShowItems.string)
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
        CommandButton(.plain, role: .destructive, action: { isConfirmingDelete = true }) {
            Text(Words.typeDelete.string)
        }
        .disabled(blocked != nil)
        .ownerWriteControl(needs: .schemaWrite)
        .help(Text(verbatim: blocked ?? ""))
    }

    /// Why the type cannot be deleted now, or `nil` when it can.
    ///
    /// Until the items are counted, the type cannot be deleted.
    static func deleteBlock(of row: TypeRow, in types: TypesModel) -> String? {
        guard let count = types.count(of: row.id) else { return Words.typeChecking.string }
        if count > 0 { return Words.refusalTypeInUse.string }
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
        SurfaceSection(grouped: true) {
            if types.conflicts[id] != nil {
                conflictRow(types)
            }
            if editable {
                wordRow(Words.typeName.string, \.label, row: row, types: types)
                wordRow(Words.typePlural.string, \.plural, row: row, types: types)
                wordRow(Words.typeDescription.string, \.description, row: row, types: types)
                iconRow(row, types: types)
            } else {
                SurfaceRow(Text(Words.typeName.string), detail: Text(verbatim: row.type.label ?? ""))
                SurfaceRow(Text(Words.typePlural.string), detail: Text(verbatim: row.type.plural))
                SurfaceRow(
                    Text(Words.typeDescription.string), detail: Text(verbatim: row.type.description ?? ""))
                SurfaceRow(Text(Words.typeIcon.string)) {
                    TypeIcon(
                        row.type.icon, family: TypesModel.family(of: row.type, in: types.rows), size: PartSize.icon)
                }
            }
            SurfaceRow(
                Text(Words.typeIdentifier.string), detail: Text(Words.typeIdentifierFixed.string)
            ) {
                Text(verbatim: row.id)
                    .textStyle(.body)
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
        SurfaceRow(Text(verbatim: name), detail: problemText(types, .words)) {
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
            .ownerWriteControl(needs: .schemaWrite)
            .onSubmit {
                Task { await types.saveWords(of: id) }
            }
        }
    }

    /// The row a conflict shows: what the owner typed stays as it is, and the owner takes the current type or keeps theirs.
    private func conflictRow(_ types: TypesModel) -> some View {
        SurfaceRow(Text(Words.typeConflict.string)) {
            HStack(spacing: Spacing.step8) {
                CommandButton(.plain, action: { types.useCurrent(id) }) {
                    Text(Words.typeUseCurrent.string)
                }
                .ownerWriteControl(needs: .schemaWrite)
                .help(Text(verbatim: Words.typeUseCurrentHelp.string))
                CommandButton(.main, action: { types.keepMine(id) }) {
                    Text(Words.typeKeepMine.string)
                }
                .ownerWriteControl(needs: .schemaWrite)
            }
        }
    }

    /// The Icon pop-up: the icon the type shows, from the icons Marfa draws for a type.
    private func iconRow(_ row: TypeRow, types: TypesModel) -> some View {
        let current = row.type.icon ?? ""
        let selection = Binding<String>(
            get: { current },
            set: { value in Task { await types.setIcon(value.isEmpty ? nil : value, of: id) } })
        return SurfaceRow(Text(Words.typeIcon.string), detail: problemText(types, .icon)) {
            PopUp(Text(Words.typeIcon.string), selection: selection) {
                Text(Words.typeIconDefault.string).tag("")
                ForEach(TypeIconChoice.options(current: current), id: \.self) { icon in
                    Text(verbatim: TypeIconChoice.name(of: icon)).tag(icon)
                }
            }
            .ownerWriteControl(needs: .schemaWrite)
        }
    }

    /// The reason a change to one part of the type was not made, under that part's row, and nowhere else.
    ///
    /// The words stay as the owner typed them.
    private func problemText(_ types: TypesModel, _ change: TypeChange) -> Text? {
        // A conflict has its own row with the choices, so its reason is not repeated under the words.
        if change == .words, types.conflicts[id] != nil { return nil }
        guard let problem = types.problems[id], problem.change == change else { return nil }
        return Text(verbatim: problem.failure.message)
    }

    // MARK: Fields

    @ViewBuilder private func fields(_ row: TypeRow, in types: TypesModel) -> some View {
        let fields = row.type.fields
        let editable = types.canChangeDefinitions && (row.group == .yours || row.group == .fromApps)
        VStack(alignment: .leading, spacing: Spacing.step8) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "\(Words.typeFields.string)  \(fields.count)")
                    .textStyle(.headline)
                    .foregroundStyle(DesignColor.text)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Spacing.step8)
                if editable {
                    CommandButton(.plain, action: { isAddingField = true }) {
                        Text(Words.typeAddField.string)
                    }
                    .ownerWriteControl(needs: .schemaWrite)
                }
            }
            .padding(.horizontal, Spacing.textEdge)
            if fields.isEmpty, !isAddingField {
                SurfaceSection(grouped: true) {
                    SurfaceRow(Text(Words.typeNoFields.string), detail: Text(Words.typeNoFieldsDetail.string))
                }
            } else {
                OwnerTable(
                    nameTitle: Text(Words.typeName.string),
                    columns: [
                        OwnerColumn(Text(Words.typeKind.string), width: 170, priority: 3),
                        OwnerColumn(Text(Words.typeRequired.string), width: 110, priority: 2),
                        OwnerColumn(Text(Words.typeDetails.string), width: 260, priority: 1),
                    ],
                    rows: fields.map(FieldLine.init), selection: .constant(nil),
                    title: { Text(verbatim: $0.field.label) },
                    cell: { line, index in
                        switch index {
                        case 0: Text(verbatim: Words.kind(line.field.type))
                        case 1: Text(line.field.required ? Words.typeRequired.string : "")
                        default: Text(verbatim: line.details)
                        }
                    },
                    actions: { _ in EmptyView() })
            }
            if isAddingField, editable {
                addFieldRow(row, in: types)
            }
        }
    }

    /// The row that adds a field: its name with the keyboard, its kind, whether it is required, then Cancel and Add.
    ///
    /// Return adds the field once it has a valid name, and Escape cancels.
    private func addFieldRow(_ row: TypeRow, in types: TypesModel) -> some View {
        VStack(alignment: .leading, spacing: Spacing.step8) {
            HStack(spacing: Spacing.step8) {
                BoxedTextField(Text(Words.typeFieldName.string), text: $newField.name)
                    .focused($isFieldNameFocused)
                    .ownerWriteControl(needs: .schemaWrite)
                    .onSubmit {
                        if newField.isValid { Task { await addField(row, in: types) } }
                    }
                PopUp(Text(Words.typeKind.string), selection: $newField.kind) {
                    ForEach(NewFieldDraft.kinds, id: \.self) { kind in
                        Text(verbatim: Words.kind(kind)).tag(kind)
                    }
                }
                .ownerWriteControl(needs: .schemaWrite)
                Toggle(isOn: $newField.isRequired) {
                    EmptyView()
                }
                .toggleStyle(.checkbox)
                .accessibilityLabel(Text(Words.typeRequired.string))
                .ownerWriteControl(needs: .schemaWrite)
                Spacer(minLength: Spacing.step8)
                CommandButton(.plain, action: cancelAddingField) {
                    Text(Words.typeCancel.string)
                }
                CommandButton(.main, action: { Task { await addField(row, in: types) } }) {
                    Text(Words.typeAdd.string)
                }
                .disabled(!newField.isValid)
                .ownerWriteControl(needs: .schemaWrite)
            }
            if newField.kind == "enum" {
                BoxedTextField(Text(Words.typeChoicesPlaceholder.string), text: $newField.choices)
                    .ownerWriteControl(needs: .schemaWrite)
            }
            if let problem = problemText(types, .field) {
                problem.textStyle(.callout).foregroundStyle(DesignColor.textSecondary)
            }
        }
        .padding(.horizontal, Spacing.textEdge)
        .onKeyPress(.escape) {
            cancelAddingField()
            return .handled
        }
        .onAppear { isFieldNameFocused = true }
    }

    private func cancelAddingField() {
        newField = NewFieldDraft()
        isAddingField = false
    }

    private func addField(_ row: TypeRow, in types: TypesModel) async {
        let draft = newField
        guard draft.isValid else { return }
        let field = NewTypeField(
            name: draft.name, label: draft.name, kind: draft.kind, choices: draft.choiceList,
            isRequired: draft.isRequired, isSearchable: false)
        if await types.change(row.id, [.addField(field)]) == nil {
            cancelAddingField()
        }
    }

    // MARK: Feed

    @ViewBuilder private func feed(_ row: TypeRow, in types: TypesModel) -> some View {
        let days = Binding<Int?>(
            get: { row.type.feedDays },
            set: { days in
                Task { await types.change(row.id, [.feedDays(days)]) }
            })
        SurfaceSection(
            Text(Words.typeFeed.string), caption: Text(Words.typeFeedKept.string), grouped: true
        ) {
            SurfaceRow(Text(Words.typeFeedBin.string), detail: problemText(types, .feed)) {
                PopUp(Text(Words.typeFeedBin.string), selection: days) {
                    Text(Words.typeFeedNever.string).tag(Int?.none)
                    Text(Words.typeFeed7.string).tag(Int?.some(7))
                    Text(Words.typeFeed30.string).tag(Int?.some(30))
                    Text(Words.typeFeed90.string).tag(Int?.some(90))
                }
                .disabled(!types.canChangeDefinitions || !(row.group == .yours || row.group == .fromApps))
                .ownerWriteControl(needs: .schemaWrite)
            }
        }
    }
}

/// One field of a type, as a row of its table.
private struct FieldLine: Identifiable {
    let field: TypeField
    var id: String { field.name }

    /// The field's choices and status words, in the order the Marfa holds them, or nothing for another kind.
    var details: String {
        let choices = (member("enum_values")?.array ?? []).compactMap(\.string)
        let statuses = (member("status_values")?.array ?? []).compactMap { word in
            word.object?.members.first { $0.key == "value" }?.value.string
        }
        return (choices + statuses).joined(separator: ", ")
    }

    private func member(_ key: String) -> JSONValue? {
        field.definition.members.first { $0.key == key }?.value
    }
}

/// The icons the Icon pop-up offers: a set Marfa draws for types, from the Lucide release it pins.
enum TypeIconChoice {
    static let lucide = [
        "lucide:sprout", "lucide:utensils", "lucide:file-text", "lucide:bookmark", "lucide:square-check",
        "lucide:file", "lucide:image", "lucide:video", "lucide:globe", "lucide:highlighter",
        "lucide:message-square", "lucide:ticket", "lucide:rss", "lucide:box", "lucide:tag", "lucide:book-open",
        "lucide:leaf", "lucide:flower", "lucide:house", "lucide:car", "lucide:plane", "lucide:heart", "lucide:star",
        "lucide:notebook", "lucide:calendar", "lucide:camera", "lucide:gift", "lucide:package", "lucide:wrench",
    ]

    /// The offered icons, with the type's own icon added first when it is not one of them.
    static func options(current: String) -> [String] {
        current.isEmpty || lucide.contains(current) ? lucide : [current] + lucide
    }

    /// The icon's name, without its set.
    static func name(of icon: String) -> String {
        icon.split(separator: ":", maxSplits: 1).last.map(String.init) ?? icon
    }
}

/// The field row's typed draft, kept until the field is added.
struct NewFieldDraft: Hashable {
    var name = ""
    /// The Marfa's name for the kind, such as `string`.
    var kind = "string"
    /// The choices of a choice field, separated by commas.
    var choices = ""
    var isRequired = false

    /// The kinds the owner can add.
    ///
    /// A status field needs its words, which this row does not take yet.
    static let kinds = ["string", "number", "integer", "boolean", "date", "datetime", "url", "email", "enum"]

    /// A field's name is a lower case letter, then letters, digits or underscores, up to 63 characters, and a choice
    /// field has at least one choice.
    var isValid: Bool {
        guard name.wholeMatch(of: /[a-z][a-z0-9_]{0,62}/) != nil else { return false }
        return kind != "enum" || !choiceList.isEmpty
    }

    var choiceList: [String] {
        choices.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
