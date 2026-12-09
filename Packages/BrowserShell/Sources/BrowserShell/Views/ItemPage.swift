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
                    panes: model.services.panes, files: model.backend, reader: model.backend, forms: model.backend,
                    types: model.typeNames,
                    actions: model.itemActions(for: watcher.itemID),
                    editing: PanelEditing(
                        backend: model.backend, properties: model.propertyEdits, unsaved: model.services.unsavedText,
                        tagsChanged: { [model] in await model.refreshTags() }),
                    webPictures: model.services.preferences.webPictures,
                    titleCaret: model.titleCaretAfterAdd.flatMap { $0.itemID == watcher.itemID ? $0.range : nil }),
                besideList: model.isItemBesideList, panelShown: $model.infoPanelShown,
                tagPickerShown: $model.panelTagPickerShown)
        } else {
            LoadingSpinner()
        }
    }
}

/// An item in a window of its own.
///
/// The window follows its item as the main window does, and says when it is gone. Its title is the item's name. It
/// runs on a shell model of its own that acts on the item alone, so the item commands in the menus, the page's menu
/// and what is said of an action are the main window's.
public struct ItemWindowView: View {
    private let value: ItemWindowValue
    private let services: BrowserServices
    private let backend: any ShellBackend
    @State private var shell: ShellModel
    @State private var watcher: ItemWatcher
    @State private var typesRead = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow

    /// - Parameters:
    ///   - setAside: The open Marfa's property changes set aside, which the main window lists, so a change this
    ///     window sets aside is not lost with it.
    ///   - bringBrowserForward: Brings a browser window forward, opening one when there is none, for the commands
    ///     this window hands to it.
    public init(
        value: ItemWindowValue, services: BrowserServices, backend: any ShellBackend, setAside: SetAsideChanges,
        bringBrowserForward: @escaping @MainActor () -> Void
    ) {
        self.value = value
        self.services = services
        self.backend = backend
        let watcher = ItemWatcher(itemID: value.itemID, source: services.listings)
        let shell = ShellModel(services: services, backend: backend, setAside: setAside)
        shell.windowItem = WindowItem(id: value.itemID, watcher: watcher, bringBrowserForward: bringBrowserForward)
        _watcher = State(initialValue: watcher)
        _shell = State(initialValue: shell)
    }

    public var body: some View {
        if value.instanceID == backend.instanceID {
            content
        } else {
            EmptyState(Text(verbatim: Words.otherMarfa))
        }
    }

    private var content: some View {
        Group {
            // The page waits for the types, so a file item is never drawn first as a note.
            if typesRead {
                ItemPageView(
                    watcher: watcher,
                    context: ItemPageContext(
                        panes: services.panes, files: backend, reader: backend, forms: backend,
                        types: shell.typeNames,
                        actions: shell.itemActions(for: value.itemID),
                        editing: PanelEditing(
                            backend: backend, properties: shell.propertyEdits, unsaved: services.unsavedText,
                            tagsChanged: { [shell] in await shell.refreshTags() }),
                        webPictures: services.preferences.webPictures),
                    besideList: false, panelShown: Bindable(shell).infoPanelShown,
                    tagPickerShown: Bindable(shell).panelTagPickerShown
                )
                .safeAreaInset(edge: .bottom, spacing: 0) { NoticeBar(model: shell) }
                // The notice moves the page's inset, so the page and the notice move together, as in the main window.
                .motion(value: shell.notice)
            } else {
                LoadingSpinner()
            }
        }
        .task {
            await shell.loadCatalog()
            typesRead = true
        }
        .onAppear { shell.windowItem?.close = { dismiss() } }
        .onChange(of: shell.pendingWindow) { _, value in
            guard let value else { return }
            shell.pendingWindow = nil
            openWindow(value: value)
        }
        .focusedSceneValue(\.shell, shell)
        .sheet(item: shell.dismissing(\.changeTypeTarget)) { ChangeTypeSheet(shell: shell, target: $0) }
        .deleteDialogs(model: shell)
        .navigationTitle(watcher.row.map(RowText.name) ?? Words.item)
        .frame(minWidth: 480, minHeight: 360)
    }
}
