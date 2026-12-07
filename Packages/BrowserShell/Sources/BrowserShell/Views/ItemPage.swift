import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI

/// The open item in the main window: the full pane, or the pane beside the list.
struct ItemPage: View {
    @Bindable var model: ShellModel

    var body: some View {
        if let watcher = model.watcher {
            ItemPageView(
                watcher: watcher,
                context: ItemPageContext(
                    panes: model.services.panes, files: model.backend, reader: model.backend, types: model.typeNames,
                    actions: model.itemActions(for: watcher.itemID),
                    editing: PanelEditing(
                        backend: model.backend, properties: model.propertyEdits, unsaved: model.services.unsavedText,
                        tagsChanged: { [model] in await model.refreshTags() })),
                besideList: model.isItemBesideList, panelShown: $model.infoPanelShown,
                tagPickerShown: $model.panelTagPickerShown)
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// An item in a window of its own.
///
/// The window follows its item as the main window does, and says when it is gone. Its title is the item's name.
public struct ItemWindowView: View {
    private let value: ItemWindowValue
    private let services: BrowserServices
    private let backend: any ShellBackend
    @State private var watcher: ItemWatcher
    @State private var panelShown = false
    @State private var tagPickerShown = false
    @State private var types: TypeNames?
    @State private var notice: String?
    /// The property the panel is changing, kept by the window so a value outlives the page it was typed on.
    @State private var propertyEdits: PropertyEditModel
    @Environment(\.dismiss) private var dismiss

    /// - Parameter setAside: The open Marfa's property changes set aside, which the main window lists, so a change
    ///   this window sets aside is not lost with it.
    public init(
        value: ItemWindowValue, services: BrowserServices, backend: any ShellBackend, setAside: SetAsideChanges
    ) {
        self.value = value
        self.services = services
        self.backend = backend
        _watcher = State(initialValue: ItemWatcher(itemID: value.itemID, source: services.listings))
        _propertyEdits = State(
            initialValue: PropertyEditModel(editing: backend, unsaved: services.unsavedText, setAside: setAside))
    }

    public var body: some View {
        if value.instanceID == backend.instanceID {
            content
        } else {
            ContentUnavailableView(Words.otherMarfa, systemImage: "externaldrive.badge.xmark")
        }
    }

    private var content: some View {
        Group {
            // The page waits for the types, so a file item is never drawn first as a note.
            if let types {
                ItemPageView(
                    watcher: watcher,
                    context: ItemPageContext(
                        panes: services.panes, files: backend, reader: backend, types: types, actions: actions,
                        editing: PanelEditing(
                            backend: backend, properties: propertyEdits, unsaved: services.unsavedText)),
                    besideList: false, panelShown: $panelShown, tagPickerShown: $tagPickerShown
                )
                .safeAreaInset(edge: .bottom, spacing: 0) { noticeBar }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { types = TypeNames(await backend.types()) }
        .navigationTitle(watcher.row.map(RowText.name) ?? Words.item)
        .frame(minWidth: 480, minHeight: 360)
    }

    @ViewBuilder private var noticeBar: some View {
        if let notice {
            HStack(spacing: Spacing.step12) {
                Text(verbatim: notice).lineLimit(2)
                Spacer(minLength: 0)
                Button(Words.dismiss, systemImage: "xmark") { self.notice = nil }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
            .padding(.horizontal, Spacing.step16)
            .padding(.vertical, Spacing.step8)
            .background(.bar)
            .task(id: notice) {
                try? await Task.sleep(for: .seconds(8))
                if !Task.isCancelled { self.notice = nil }
            }
        }
    }

    private var actions: ItemPageActions {
        let id = value.itemID
        let instanceID = value.instanceID
        let backend = backend
        return ItemPageActions(
            close: { dismiss() },
            putBack: { Task { _ = await backend.apply(.restore, to: [id]) } },
            setTier: { tier in Task { _ = await backend.apply(.setTier(tier), to: [id]) } },
            setArchived: { archived in Task { _ = await backend.apply(archived ? .archive : .unarchive, to: [id]) } },
            setFavourite: { on in
                let tag = ItemDetail.favouriteTag
                let result = await backend.apply(on ? .addTag(tag) : .removeTag(tag), to: [id])
                if let first = result.failures.first { notice = Words.failure(first.reason, count: 1, of: 1) }
                return result.failures.isEmpty
            },
            openItem: nil,
            copyLink: {
                notice =
                    ItemPageActions.copyAppLink(instanceID: instanceID, itemID: id) ? Words.linkCopied : Words.noLink
            },
            shareLink: ShellLinks.share(instanceID: instanceID, itemID: id, web: backend.webURL(of: id)),
            openInWindow: nil, moveToBin: nil)
    }
}
