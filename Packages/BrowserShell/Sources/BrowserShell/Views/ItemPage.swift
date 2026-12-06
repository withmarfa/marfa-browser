import BrowserCore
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
                    panes: model.services.panes, files: model.backend, types: model.typeNames,
                    actions: model.itemActions(for: watcher.itemID)),
                besideList: model.isItemBesideList, panelShown: $model.infoPanelShown)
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
    @State private var types = TypeNames()
    @Environment(\.dismiss) private var dismiss

    public init(value: ItemWindowValue, services: BrowserServices, backend: any ShellBackend) {
        self.value = value
        self.services = services
        self.backend = backend
        _watcher = State(initialValue: ItemWatcher(itemID: value.itemID, source: services.listings))
    }

    public var body: some View {
        if value.instanceID == backend.instanceID {
            content
        } else {
            ContentUnavailableView(Words.otherMarfa, systemImage: "externaldrive.badge.xmark")
        }
    }

    private var content: some View {
        ItemPageView(
            watcher: watcher,
            context: ItemPageContext(
                panes: services.panes, files: backend, types: types, actions: actions),
            besideList: false, panelShown: $panelShown
        )
        .task { types = TypeNames(await backend.types()) }
        .navigationTitle(watcher.row.map(RowText.name) ?? Words.item)
        .frame(minWidth: 480, minHeight: 360)
    }

    private var actions: ItemPageActions {
        let id = value.itemID
        let backend = backend
        let link = ShellLinks.share(instanceID: value.instanceID, itemID: id, web: backend.webURL(of: id))
        return ItemPageActions(
            close: { dismiss() },
            putBack: { Task { _ = await backend.apply(.restore, to: [id]) } },
            setTier: { tier in Task { _ = await backend.apply(.setTier(tier), to: [id]) } },
            setArchived: { archived in Task { _ = await backend.apply(archived ? .archive : .unarchive, to: [id]) } },
            copyLink: { if let link { Pasteboard.copy(link.absoluteString) } },
            openInWindow: nil, moveToBin: nil)
    }
}
