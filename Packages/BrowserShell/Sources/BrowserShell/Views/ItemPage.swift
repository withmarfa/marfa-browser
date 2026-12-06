import BrowserCore
import SwiftUI

/// The open item in the main window: the full pane, or the pane beside the list.
struct ItemPage: View {
    let model: ShellModel

    var body: some View {
        if let watcher = model.watcher {
            ItemContent(
                watcher: watcher, panes: model.services.panes, infoShown: model.infoPanelShown,
                close: { model.closeItem() },
                putBack: { Task { await model.apply(.restore, to: [watcher.itemID]) } }
            )
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// What one item shows: its editor from the pane provider, or a message when the item is gone.
///
/// An item deleted elsewhere is a state the page says, not a fault: the editor is taken away so nothing is saved into
/// an item that is no longer there.
struct ItemContent: View {
    let watcher: ItemWatcher
    let panes: PaneProviders
    let infoShown: Bool
    let close: () -> Void
    let putBack: () -> Void

    var body: some View {
        let status = watcher.status
        Group {
            switch status {
            case .loading:
                ProgressView(Words.reading).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .missing:
                ContentUnavailableView {
                    Label(Words.itemGone, systemImage: "questionmark.folder")
                } description: {
                    Text(Words.itemGoneHint)
                } actions: {
                    Button(Words.closeItem, action: close)
                }
            case .present, .inBin:
                // One editor for both states, so moving the item to the Bin or back keeps the editor that is open.
                VStack(spacing: 0) {
                    if case .inBin = status { binNote }
                    panes.editor(watcher.itemID).id(watcher.itemID)
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            if infoShown, case .present = status { InfoPanel() }
        }
    }

    private var binNote: some View {
        HStack {
            Text(Words.itemInBin)
            Spacer(minLength: 0)
            Button(Words.putBack, action: putBack)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.quinary)
    }
}

/// The panel that floats over the item for its properties.
///
/// It is empty until the properties are built, and holds the place for them.
struct InfoPanel: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Words.properties).font(.headline)
            Text(Words.propertiesSoon).font(.callout).foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(width: 260, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .shadow(radius: 8, y: 2)
        .padding(12)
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
    @State private var infoShown = false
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
        ItemContent(
            watcher: watcher, panes: services.panes, infoShown: infoShown,
            close: { dismiss() },
            putBack: { Task { _ = await backend.apply(.restore, to: [value.itemID]) } }
        )
        .navigationTitle(watcher.row.map(RowText.name) ?? Words.item)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if let link = shareLink {
                    ShareLink(item: link) { Label(Words.share, systemImage: "square.and.arrow.up") }
                }
                Button(Words.properties, systemImage: "info.circle") { infoShown.toggle() }
                    .help(Words.properties)
            }
        }
        .frame(minWidth: 480, minHeight: 360)
    }

    private var shareLink: URL? {
        ShellLinks.share(instanceID: value.instanceID, itemID: value.itemID, web: backend.webURL(of: value.itemID))
    }
}
