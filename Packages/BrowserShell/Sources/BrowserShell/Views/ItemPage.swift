import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI

/// The open item in the main window: the full pane, or the pane beside the list.
struct ItemPage: View {
    @Bindable var model: ShellModel

    var body: some View {
        if let watcher = model.page.watcher {
            ItemPageView(
                watcher: watcher,
                context: ItemPageContext(
                    panes: model.services.panes, files: model.backend, reader: model.backend, forms: model.backend,
                    types: model.marfa.catalog.typeNames,
                    actions: model.itemActions(for: watcher.itemID),
                    editing: PanelEditing(
                        backend: model.backend, properties: model.propertyEdits, unsaved: model.services.unsavedText,
                        tags: { [catalog = model.marfa.catalog] in catalog.tags }),
                    webPictures: model.services.preferences.webPictures,
                    titleCaret: model.page.titleCaretAfterAdd.flatMap { $0.itemID == watcher.itemID ? $0.range : nil }),
                besideList: model.isItemBesideList, panelShown: Bindable(model.sheets).infoPanelShown)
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
    @State private var shell: ShellModel
    @State private var watcher: ItemWatcher
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow

    /// - Parameters:
    ///   - marfa: The open Marfa's model, which every window of the Marfa shares, so a change this window sets aside
    ///     is not lost with it.
    ///   - bringBrowserForward: Brings a browser window forward, opening one when there is none, for the commands
    ///     this window hands to it.
    public init(
        value: ItemWindowValue, marfa: MarfaModel,
        bringBrowserForward: @escaping @MainActor () -> Void
    ) {
        self.value = value
        let watcher = ItemWatcher(itemID: value.itemID, source: marfa.services.listings)
        let shell = ShellModel(marfa: marfa)
        shell.windowItem = WindowItem(id: value.itemID, watcher: watcher, bringBrowserForward: bringBrowserForward)
        _watcher = State(initialValue: watcher)
        _shell = State(initialValue: shell)
    }

    /// The Marfa this window's shell was made for, which the app keys the window on, so a window never holds a shell
    /// of one Marfa and the model of another.
    private var marfa: MarfaModel { shell.marfa }

    public var body: some View {
        if value.instanceID == marfa.instanceID {
            content
        } else {
            EmptyState(Text(verbatim: Words.otherMarfa.string))
        }
    }

    private var content: some View {
        Group {
            // The page waits for the types, so a file item is never drawn first as a note.
            if marfa.catalog.hasRead {
                ItemPageView(
                    watcher: watcher,
                    context: ItemPageContext(
                        panes: marfa.services.panes, files: marfa.backend, reader: marfa.backend,
                        forms: marfa.backend, types: marfa.catalog.typeNames,
                        actions: shell.itemActions(for: value.itemID),
                        editing: PanelEditing(
                            backend: marfa.backend, properties: shell.propertyEdits,
                            unsaved: marfa.services.unsavedText,
                            tags: { [catalog = marfa.catalog] in catalog.tags }),
                        webPictures: marfa.services.preferences.webPictures),
                    besideList: false, panelShown: Bindable(shell.sheets).infoPanelShown
                )
                .safeAreaInset(edge: .bottom, spacing: 0) { NoticeBar(model: shell) }
                // The notice moves the page's inset, so the page and the notice move together, as in the main window.
                .motion(value: shell.notice)
            } else {
                LoadingSpinner()
            }
        }
        .onAppear { shell.windowItem?.close = { dismiss() } }
        .onChange(of: shell.openCollectionID, initial: true) { shell.showCollectionInstead() }
        .onChange(of: shell.pendingWindow) { _, value in
            guard let value else { return }
            shell.pendingWindow = nil
            openWindow(value: value)
        }
        .focusedSceneValue(\.shell, shell)
        .environment(\.findTarget, shell.findTarget)
        .sheet(item: Bindable(shell.sheets).tagSheet) { TagSheet(sheets: shell.sheets, target: $0) }
        .sheet(item: shell.sheets.dismissing(\.changeTypeTarget)) { ChangeTypeSheet(sheets: shell.sheets, target: $0) }
        .deleteDialogs(shell.deletes, catalog: shell.marfa.catalog)
        .navigationTitle(watcher.row.map(RowText.name) ?? Words.item.string)
        .frame(minWidth: 480, minHeight: 360)
    }
}
