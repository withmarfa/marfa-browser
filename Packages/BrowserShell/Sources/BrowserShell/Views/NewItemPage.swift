import BrowserCore
import BrowserDesign
import SwiftUI

import enum Marfa.Tier

/// A new item on its own page (K11).
///
/// A bar says what is being made, with Info, Cancel and Add; then come the title, where the item lands, only the fields
/// its type requires, and its text. The type’s other fields are in the panel (K11c).
///
/// It is drawn where the item will be once it is added, in the same column as the item's page, so Add turns it into the
/// item's page where it stands.
struct NewItemPage: View {
    let shell: ShellModel
    @Bindable var page: NewItemModel
    @State private var panelShown = false
    @State private var collectionsShown = false
    @State private var tagsShown = false
    @State private var panelTagsShown = false
    @State private var choices: CollectionChoices?
    @State private var tagPicker: TagPickerModel?

    private var preferences: AppPreferences { shell.services.preferences }

    var body: some View {
        VStack(spacing: 0) {
            bar
            PageContainer(column, top: .item) {
                heading
            } scrolling: {
                if page.hasText {
                    PageColumn(column) {
                        PlainTextArea(
                            text: $page.text, label: Words.newItemText,
                            fontSize: CGFloat(preferences.editorTextSize),
                            usesSmartQuotes: preferences.usesSmartQuotes, checksSpelling: preferences.checksSpelling,
                            keyboardRequest: page.keyboardRequest(for: .text))
                    }
                    .padding(.top, Spacing.step24)
                    .padding(.bottom, Spacing.step24)
                    .disabled(page.isLocked)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .modifier(NewItemPanelPlacement(isShown: $panelShown) { panel.disabled(page.isLocked) })
        .onAppear { page.appear() }
        .onDisappear { page.disappear() }
        .onChange(of: page.isLocked) { _, isLocked in
            guard isLocked else { return }
            collectionsShown = false
            tagsShown = false
            panelTagsShown = false
        }
        .onChange(of: page.keyboard) { _, request in
            // A field of the panel asked for, as by ⌘↩, shows the panel first.
            if case .field(let name)? = request?.field, page.otherFields.contains(where: { $0.name == name }) {
                panelShown = true
            }
        }
        .alert(
            Words.newItemLeaveTitle,
            isPresented: Binding(
                get: { shell.newItemLeave != nil }, set: { if !$0 { shell.keepEditingNewItem() } })
        ) {
            Button(Words.keepEditing, role: .cancel) { shell.keepEditingNewItem() }
                .keyboardShortcut(.defaultAction)
            Button(Words.discard, role: .destructive) { shell.discardNewItem() }
        } message: {
            Text(Words.newItemLeaveMessage)
        }
        // A quit ends the question as Keep Editing does, rather than being refused without a word.
        .dialogPreventsAppTermination(false)
        .dismissalConfirmationDialog(
            Text(Words.newItemLeaveTitle),
            shouldPresent: page.asksBeforeClosing && !shell.services.unsavedText.quitting
        ) {
            Button(Words.discard, role: .destructive) { shell.discardNewItemAsWindowCloses() }
            Button(Words.keepEditing, role: .cancel) {}
                .keyboardShortcut(.defaultAction)
        } message: {
            Text(Words.newItemLeaveMessage)
        }
    }

    /// The column the item's page sets its title and text in, as the Editor settings say.
    private var column: PageWidth {
        switch preferences.editorPageWidth {
        case .narrow: .narrow
        case .standard: .reading
        case .wide: .sound
        }
    }

    // MARK: Bar

    private var bar: some View {
        let look = ItemTypeLook(type: page.type, in: shell.typeNames)
        return ItemBar(
            new: Text(verbatim: Words.newType(page.typeName)), panelIsShown: panelShown,
            onPanel: { panelShown.toggle() }, cancel: Text(DesignWords.cancel), add: Text(DesignWords.add),
            canAdd: page.canAdd, canCancel: page.canCancel, addHelp: page.addReason.map { Text(verbatim: $0) },
            onCancel: { shell.cancelNewItem() }, onAdd: { Task { await shell.addNewItem() } },
            onUnavailable: { page.showFirstMissing() },
            lead: { TypeIcon(look.icon, family: look.family) })
    }

    // MARK: Page

    private var heading: some View {
        VStack(alignment: .leading, spacing: 0) {
            ItemHeading(
                title: $page.title, placeholder: Words.newItemTitle, onSubmit: { page.titleSubmitted() },
                onLock: { page.titleCaret = $0 }
            )
            .takesKeyboard(once: page.keyboardRequest(for: .title))
            place
                .padding(.top, Spacing.step12)
            if let failure = page.failure {
                Advice(Text(verbatim: failure), symbol: .warning)
                    .padding(.top, Spacing.step24)
            }
            if !page.requiredFields.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    ForEach(page.requiredFields) { field in
                        RequiredFieldRow(Text(verbatim: field.label)) {
                            NewFieldControl(field: field, page: page, placeholder: Text(DesignWords.required))
                        }
                    }
                }
                .padding(.top, Spacing.step24)
            }
        }
        .disabled(page.isLocked)
    }

    /// Where the item lands: Library or Feed, its collections, and Add Tag.
    private var place: some View {
        NewItemPlace(
            tier: Text(page.tier == .feed ? DesignWords.feed : DesignWords.library),
            tierSymbol: page.tier == .feed ? .feed : .library,
            tierMenu: {
                Button(DesignWords.library.string) { page.setTier(.library) }
                Button(DesignWords.feed.string) { page.setTier(.feed) }
            },
            collections: Text(verbatim: collectionWords ?? DesignWords.addToCollection.string),
            hasCollections: !page.collections.isEmpty, collectionsShown: $collectionsShown,
            collectionPicker: { collectionPicker },
            addTag: Text(verbatim: page.tags.isEmpty ? Words.addTag : page.tags.joined(separator: ", ")),
            tagPickerShown: $tagsShown, tagPicker: { tagPickerView })
    }

    private var collectionWords: String? {
        guard !page.collections.isEmpty else { return nil }
        return page.collections.map(name(of:)).joined(separator: ", ")
    }

    private func name(of id: String) -> String {
        if let name = page.names[id], !name.isEmpty { return name }
        if id == shell.collectionID, !shell.collectionName.isEmpty { return shell.collectionName }
        return Words.untitled
    }

    @ViewBuilder private var collectionPicker: some View {
        if let choices {
            @Bindable var choices = choices
            CollectionPicker(
                placeholder: Text(DesignWords.search), query: $choices.query, rows: choices.rows,
                chosen: Set(page.collections), newCollection: Text(verbatim: BrowserCommand.newCollection.title),
                onToggle: { page.toggle(collection: $0.id, name: $0.name) },
                onNew: {
                    collectionsShown = false
                    shell.nameSheet = .newCollectionToJoin
                })
        } else {
            Color.clear
                .scaledFrame(width: PartSize.tagPicker, height: PartSize.tagPickerRows)
                .onAppear {
                    choices = CollectionChoices(listings: shell.services.listings, search: shell.backend)
                }
        }
    }

    @ViewBuilder private var tagPickerView: some View {
        if let tagPicker {
            TagPickerHostView(model: tagPicker)
                .task { tagPicker.update(use: shell.tags, have: page.tags) }
        } else {
            Color.clear
                .scaledFrame(width: PartSize.tagPicker, height: PartSize.tagPickerRows)
                .onAppear { tagPicker = makeTagPicker() }
        }
    }

    /// The tag picker, whose choices change only the page: the tags go with the item when it is made.
    private func makeTagPicker() -> TagPickerModel {
        let page = page
        return TagPickerModel(
            itemID: page.id.uuidString, have: page.tags, use: shell.tags, unsaved: shell.services.unsavedText,
            setTag: { name, on in
                page.setTag(name, on: on)
                return nil
            })
    }

    // MARK: Panel

    private var panel: some View {
        VStack(alignment: .leading, spacing: Spacing.step16) {
            PanelPlace(page.tier == .feed ? .feed : .library) { page.setTier($0 == .feed ? .feed : .library) }
            NewItemProperties(page: page)
            if let parent = page.parent {
                PanelSection(.links) {
                    PanelLinks([
                        PanelLinkGroup(
                            id: "parent", label: Text(verbatim: Words.quickAddParent),
                            links: [
                                PanelLink(
                                    id: parent, name: page.names[parent] ?? Words.untitled, icon: nil,
                                    family: .of(type: "", ancestors: []))
                            ])
                    ])
                }
            }
            PanelSection(
                .tags, count: page.tags.count, onAdd: { panelTagsShown.toggle() },
                isAddShown: $panelTagsShown, addPopover: { tagPickerView }
            ) {
                if !page.tags.isEmpty { Tags(page.tags) }
            }
        }
    }
}

/// The type's fields in the panel: each field's value, which a click turns into its control.
private struct NewItemProperties: View {
    let page: NewItemModel
    /// A new item holds no values yet, so its fields show until the person hides the empty ones.
    @State private var showsEmpty = true
    @State private var editing: String?

    var body: some View {
        let fields = page.form?.fields ?? []
        let filled = fields.filter { page.properties[$0.name].flatMap(NewItemModel.words) != nil }
        let shown = fields.filter { field in
            showsEmpty || editing == field.name || filled.contains { $0.name == field.name }
        }
        PanelProperties(count: filled.count, showsEmpty: filled.count < fields.count ? $showsEmpty : nil) {
            ForEach(shown) { field in
                if editing == field.name {
                    PanelPropertyRow(Text(verbatim: field.label)) {
                        NewFieldControl(field: field, page: page, placeholder: Text(verbatim: field.label))
                            .onSubmit { editing = nil }
                    }
                } else {
                    PanelPropertyRow(Text(verbatim: field.label)) {
                        PanelPropertyValue(value(of: field)) {
                            editing = field.name
                            page.ask(.field(field.name))
                        }
                    }
                }
            }
        }
        .onChange(of: page.keyboard) { _, request in
            if case .field(let name)? = request?.field, !page.requiredFields.contains(where: { $0.name == name }) {
                editing = name
            }
        }
    }

    private func value(of field: NewItemField) -> Text {
        guard let words = page.properties[field.name].flatMap(NewItemModel.words) else {
            return Text(verbatim: Words.noValue).foregroundStyle(DesignColor.textSecondary)
        }
        return Text(verbatim: words)
    }
}

/// The control for a field's kind: a text field for words, a number or an address, a pop-up for a choice, the Mac's
/// date field for a date, and a switch for yes or no.
private struct NewFieldControl: View {
    let field: NewItemField
    let page: NewItemModel
    let placeholder: Text

    var body: some View {
        switch field.kind {
        case .text, .number, .url, .email:
            BoxedTextField(placeholder, text: text)
                .takesKeyboard(once: page.keyboardRequest(for: .field(field.name)))
        case .choice(let choices):
            PopUp(Text(verbatim: field.label), selection: text) {
                Text(DesignWords.choose).tag("")
                ForEach(choices) { choice in
                    Text(verbatim: choice.value).tag(choice.value)
                }
            }
        case .date, .dateTime:
            if let entry = page.properties[field.name], entry.hasTime != nil {
                DatePicker(
                    selection: date(entry),
                    displayedComponents: entry.hasTime == true ? [.date, .hourAndMinute] : .date
                ) { Text(verbatim: field.label) }
                .datePickerStyle(.field)
                .labelsHidden()
            } else {
                Button(DesignWords.choose.string) {
                    page.set(field.name, to: field.kind == .date ? .day(.now) : .date(.now))
                }
            }
        case .boolean:
            Toggle(isOn: flag) { Text(verbatim: field.label) }
                .labelsHidden()
                .toggleStyle(.switch)
        }
    }

    private var text: Binding<String> {
        Binding(
            get: { if case .text(let text)? = page.properties[field.name] { text } else { "" } },
            set: { page.set(field.name, to: .text($0)) })
    }

    private func date(_ entry: PropertyEntry) -> Binding<Date> {
        Binding(
            get: {
                switch page.properties[field.name] {
                case .date(let date)?, .day(let date)?: date
                default: .now
                }
            },
            set: { page.set(field.name, to: entry.hasTime == true ? .date($0) : .day($0)) })
    }

    private var flag: Binding<Bool> {
        Binding(
            get: { if case .flag(let flag)? = page.properties[field.name] { flag } else { false } },
            set: { page.set(field.name, to: .flag($0)) })
    }
}

/// Puts the panel on the page as the item's page does: floating over it, or in the system's inspector once the desk is
/// wide, so it is where it will be once the item is added.
private struct NewItemPanelPlacement<PanelContent: View>: ViewModifier {
    @Binding var isShown: Bool
    @ViewBuilder let panel: PanelContent
    @Environment(\.deskWidth) private var deskWidth
    @State private var pageWidth: CGFloat = 0

    private var isFixed: Bool { (deskWidth ?? pageWidth) >= PartSize.wideDesk }

    func body(content: Content) -> some View {
        content
            .floatingPanel(isShown: isShown && !isFixed) {
                ZStack {
                    if isShown, !isFixed {
                        Panel { panel }.transition(.motion(from: .trailing))
                    }
                }
                .motion(value: isShown)
            }
            .fixedPanel(isPresented: Binding(get: { isShown && isFixed }, set: { if isFixed { isShown = $0 } })) {
                panel
            }
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }, action: { pageWidth = $0 })
    }
}
