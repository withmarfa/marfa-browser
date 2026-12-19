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
                            text: $page.text, label: Words.newItemText.string,
                            fontSize: CGFloat(preferences.editorTextSize),
                            usesSmartQuotes: preferences.usesSmartQuotes, checksSpelling: preferences.checksSpelling,
                            keyboardRequest: page.keyboardRequest(for: .text))
                    }
                    .padding(.top, Spacing.step24)
                    .padding(.bottom, Spacing.step24)
                    .disabled(page.isLocked)
                }
            }
            .clearOfFloatingPanel()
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
            Words.newItemLeaveTitle.string,
            isPresented: Binding(
                get: { shell.sheets.newItemLeave != nil }, set: { if !$0 { shell.sheets.keepEditingNewItem() } })
        ) {
            Button(Words.keepEditing.string, role: .cancel) { shell.sheets.keepEditingNewItem() }
                .keyboardShortcut(.defaultAction)
            Button(Words.discard.string, role: .destructive) { shell.sheets.discardNewItem() }
        } message: {
            Text(Words.newItemLeaveMessage.string)
        }
        // A quit ends the question as Keep Editing does, rather than being refused without a word.
        .dialogPreventsAppTermination(false)
        .dismissalConfirmationDialog(
            Text(Words.newItemLeaveTitle.string),
            shouldPresent: page.asksBeforeClosing && !shell.services.unsavedText.quitting
        ) {
            Button(Words.discard.string, role: .destructive) { shell.sheets.discardNewItemAsWindowCloses() }
            Button(Words.keepEditing.string, role: .cancel) {}
                .keyboardShortcut(.defaultAction)
        } message: {
            Text(Words.newItemLeaveMessage.string)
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
        let look = ItemTypeLook(type: page.type, in: shell.marfa.catalog.typeNames)
        return ItemBar(
            new: Text(verbatim: Words.newType(page.typeName)), panelIsShown: panelShown,
            onPanel: { panelShown.toggle() }, cancel: Text(DesignWords.cancel), add: Text(DesignWords.add),
            canAdd: page.canAdd, canCancel: page.canCancel, cancelsOnEscape: !page.isInField,
            addHelp: page.addReason.map { Text(verbatim: $0) },
            onCancel: { shell.sheets.cancelNewItem() }, onAdd: { Task { await shell.addNewItem() } },
            onUnavailable: { page.showFirstMissing() },
            lead: { TypeIcon(look.icon, family: look.family) })
    }

    // MARK: Page

    private var heading: some View {
        VStack(alignment: .leading, spacing: 0) {
            if page.showsTitle {
                ItemHeading(
                    title: $page.title, placeholder: Words.newItemTitle.string, onSubmit: { page.titleSubmitted() },
                    onLock: { page.titleCaret = $0 }
                )
                .takesKeyboard(once: page.keyboardRequest(for: .title))
            }
            place
                .padding(.top, page.showsTitle ? Spacing.step12 : 0)
            if let failure = page.failure {
                Advice(Text(verbatim: failure), symbol: .warning)
                    .padding(.top, Spacing.step24)
            }
            if !page.requiredFields.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    ForEach(page.requiredFields) { field in
                        RequiredFieldRow(Text(verbatim: field.label)) {
                            NewFieldControl(
                                field: field, page: page, placeholder: Text(DesignWords.required))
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
            addTag: Text(verbatim: page.tags.isEmpty ? Words.addTag.string : page.tags.joined(separator: ", ")),
            tagPickerShown: $tagsShown, tagPicker: { tagPickerView })
    }

    private var collectionWords: String? {
        guard !page.collections.isEmpty else { return nil }
        return page.collections.map(name(of:)).joined(separator: ", ")
    }

    private func name(of id: String) -> String {
        if let name = page.names[id], !name.isEmpty { return name }
        if id == shell.page.collectionID, !shell.page.collectionName.isEmpty { return shell.page.collectionName }
        return Words.untitled.string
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
                    shell.sheets.nameSheet = .newCollectionToJoin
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
                .task { tagPicker.update(use: shell.marfa.catalog.tags, have: page.tags) }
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
            itemID: page.id.uuidString, have: page.tags, use: shell.marfa.catalog.tags,
            unsaved: shell.services.unsavedText,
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
                            id: "parent", label: Text(verbatim: Words.quickAddParent.string),
                            links: [
                                PanelLink(
                                    id: parent, name: page.names[parent] ?? Words.untitled.string, icon: nil,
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
    @State private var editing: String?

    var body: some View {
        let fields = page.form?.fields ?? []
        let filled = page.filledFieldCount
        let showsEmpty = Binding(get: { page.showsEmptyFields }, set: { page.showsEmptyFields = $0 })
        let shown = page.panelFields(editing: editing)
        PanelProperties(count: filled, showsEmpty: filled < fields.count ? showsEmpty : nil) {
            ForEach(shown) { field in
                if editing == field.name {
                    PanelPropertyRow(Text(verbatim: field.label)) {
                        NewFieldControl(
                            field: field, page: page, placeholder: Text(verbatim: field.label),
                            takesFocus: true, onDone: { editing = nil })
                    }
                } else {
                    PanelPropertyRow(Text(verbatim: field.label)) {
                        PanelPropertyValue(
                            value(of: field), name: field.label,
                            isEmpty: page.properties[field.name].flatMap(NewItemModel.words) == nil
                        ) {
                            editing = field.name
                            if field.kind.isTyped { page.ask(.field(field.name)) }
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
            return Text(verbatim: Words.noValue.string).foregroundStyle(DesignColor.textSecondary)
        }
        if case .choice = field.kind, case .text(let choice)? = page.properties[field.name] {
            return Text(verbatim: ItemProperties.choiceWords(choice, of: field.name))
        }
        return Text(verbatim: words)
    }
}

/// The control for a field's kind, which is the one the saved item's panel draws: Escape puts the field back and leaves
/// the page as it is, and a status or a priority reads in words.
private struct NewFieldControl: View {
    let field: NewItemField
    let page: NewItemModel
    let placeholder: Text
    /// Whether the control takes the keyboard as it appears.
    var takesFocus = false
    /// Return in a field, and Escape: the field is done.
    var onDone: (@MainActor () -> Void)?
    /// What the field held when it began, which Escape puts back.
    @State private var started: PropertyEntry??

    var body: some View {
        PropertyInput(
            label: field.label, kind: field.kind, entry: page.properties[field.name], placeholder: placeholder,
            choiceWords: { ItemProperties.choiceWords($0, of: field.name) },
            popUpWidth: takesFocus ? .full : .fitting, takesFocus: takesFocus,
            keyboardRequest: page.keyboardRequest(for: .field(field.name)),
            set: { page.set(field.name, to: $0) }, submit: onDone, chose: onDone,
            began: { started = .some(page.properties[field.name]) },
            holdsKeyboard: { page.field(field.name, holdsKeyboard: $0) },
            cancel: {
                if let started { page.set(field.name, to: started) }
                onDone?()
            })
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
