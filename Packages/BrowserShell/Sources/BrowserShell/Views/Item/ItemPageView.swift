import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI
import UniformTypeIdentifiers

/// What the item page needs from outside it.
struct ItemPageContext {
    let panes: PaneProviders
    let files: any ItemFileAccess
    let types: TypeNames
    let actions: ItemPageActions
}

/// The open item: its bar, its page and its panel.
///
/// The page is the editor from the pane provider for a note or any type with no page of its own, and a viewer for a
/// picture, PDF, web page, recording or video. An item deleted elsewhere is a state the page says, not a fault: the
/// editor is taken away so nothing is saved into an item that is no longer there.
struct ItemPageView: View {
    let watcher: ItemWatcher
    let context: ItemPageContext
    /// Whether the item sits beside the list, where the panel floats over the page and the item can be closed.
    let besideList: Bool
    @Binding var panelShown: Bool

    var body: some View {
        let status = watcher.status
        VStack(spacing: 0) {
            if let row = watcher.row {
                bar(for: row)
            } else if watcher.hasNotArrived {
                placeholderBar
            }
            page(status)
        }
        .modifier(PanelPlacement(isFloating: besideList, isShown: $panelShown) { panel })
    }

    // MARK: Bar

    private func bar(for row: ItemRow) -> some View {
        let look = ItemTypeLook(type: row.type, in: context.types)
        let holdsFile = ItemPageKind.holdsFile(type: row.type, in: context.types)
        let actions = context.actions
        let togglePanel: @MainActor () -> Void = { panelShown.toggle() }
        return ItemBar(
            name: Text(verbatim: holdsFile ? RowText.name(row) : look.name), isFavourite: false,
            panelIsShown: panelShown, onFavourite: nil, onPanel: togglePanel,
            onClose: besideList ? actions.close : nil
        ) {
            TypeIcon(look.icon, family: look.family)
        } menu: {
            Button(DesignWords.copyLink.string, action: actions.copyLink)
            if let link = actions.shareLink {
                ShareLink(item: link) { Text(Words.share) }
            }
            if let openInWindow = actions.openInWindow {
                Button(DesignWords.openInNewWindow.string, action: openInWindow)
            }
            Divider()
            if row.tier == .feed {
                Button(DesignWords.moveToLibrary.string) { actions.setTier(.library) }
            } else if row.tier == .library {
                Button(DesignWords.moveToFeed.string) { actions.setTier(.feed) }
            }
            if row.state == .archived {
                Button(ItemWords.unarchive) { actions.setArchived(false) }
            } else if row.state == .active {
                Button(DesignWords.archive.string) { actions.setArchived(true) }
            }
            if let moveToBin = actions.moveToBin, row.state != .trashed {
                Divider()
                Button(DesignWords.moveToBin.string, role: .destructive, action: moveToBin)
            }
        }
    }

    /// The bar of an item that has not arrived: what it is, its panel and its close are not known yet.
    private var placeholderBar: some View {
        let nothing: @MainActor () -> Void = {}
        return ItemBar(
            name: Text(verbatim: Words.item), isFavourite: false, panelIsShown: false, onFavourite: nil,
            onPanel: nothing, onClose: besideList ? context.actions.close : nil
        ) {
            TypeIcon(nil, family: .of(type: "", ancestors: []))
        } menu: {
            Button(DesignWords.copyLink.string, action: context.actions.copyLink)
        }
    }

    // MARK: Page

    @ViewBuilder private func page(_ status: ItemWatcher.Status) -> some View {
        switch status {
        case .loading:
            if watcher.hasNotArrived {
                NotHereYet()
            } else {
                ProgressView(Words.reading).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .missing:
            ContentUnavailableView {
                Label {
                    Text(verbatim: Words.itemGone)
                } icon: {
                    Image(symbol: .warning)
                }
            } description: {
                Text(verbatim: Words.itemGoneHint)
            } actions: {
                Button(Words.closeItem, action: context.actions.close)
            }
        case .present(let row), .inBin(let row):
            let inBin: Bool = if case .inBin = status { true } else { false }
            VStack(spacing: 0) {
                if case .inBin = status { binNote }
                // One editor for both states, so moving the item to the Bin or back keeps the editor that is open.
                ItemFileHost(
                    itemID: row.id, kind: ItemPageKind.of(type: row.type, in: context.types), row: row,
                    holdsFile: ItemPageKind.holdsFile(type: row.type, in: context.types),
                    inBin: inBin, files: context.files
                ) {
                    context.panes.editor(watcher.itemID).id(watcher.itemID)
                }
            }
        }
    }

    private var binNote: some View {
        Notices {
            Notice(
                Text(verbatim: Words.itemInBin), actionTitle: Text(verbatim: Words.putBack),
                onAction: context.actions.putBack)
        }
        .padding(.horizontal, Spacing.step16)
        .padding(.bottom, Spacing.step8)
    }

    // MARK: Panel

    @ViewBuilder private var panel: some View {
        if let row = watcher.row {
            ItemPanelContents(row: row, setTier: context.actions.setTier)
        }
    }
}

/// Puts the panel on the page: floating over it beside the list, or in the system's inspector in the full pane.
private struct PanelPlacement<PanelContent: View>: ViewModifier {
    let isFloating: Bool
    @Binding var isShown: Bool
    @ViewBuilder let panel: PanelContent

    func body(content: Content) -> some View {
        if isFloating {
            content.floatingPanel {
                if isShown {
                    Panel { panel }
                }
            }
        } else {
            content.fixedPanel(isPresented: $isShown) { panel }
        }
    }
}

/// What the panel holds of an item: where it is kept and the facts its row gives.
struct ItemPanelContents: View {
    let row: ItemRow
    let setTier: (Tier) -> Void

    var body: some View {
        if let choice = placeChoice {
            PanelPlace(choice) { picked in setTier(picked == .library ? .library : .feed) }
        }
        PanelSection(DesignWords.properties, showsRule: placeChoice != nil) {
            PanelFacts(
                ItemFacts.of(row).map { (label: Text(verbatim: $0.label), value: Text(verbatim: $0.value)) })
        }
    }

    private var placeChoice: PanelPlaceChoice? {
        switch row.tier {
        case .library: .library
        case .feed: .feed
        default: nil
        }
    }
}

/// An item opened before it has arrived on this Mac.
struct NotHereYet: View {
    var body: some View {
        PageColumn(.reading) {
            Text(verbatim: ItemWords.notOnThisMacYet)
                .textStyle(.largeTitle)
                .padding(.top, Spacing.step32)
            Notices {
                Notice(Text(verbatim: ItemWords.opensWhenItArrives))
            }
            .padding(.top, Spacing.step16)
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// Reads the file an item holds and shows the viewer for it, or the editor for an item that holds none.
///
/// The editor is drawn in one place whatever the file state, so it is not made again when the item's type arrives late
/// or the file finishes reading.
struct ItemFileHost<Editor: View>: View {
    let itemID: String
    let kind: ItemPageKind
    let row: ItemRow
    let holdsFile: Bool
    let inBin: Bool
    let files: any ItemFileAccess
    @ViewBuilder let editor: Editor
    @State private var load = ItemFileLoad()

    /// What the page shows now.
    private enum Content {
        case editor
        case reading
        case problem
        case viewer(URL, ItemPageKind)
    }

    private struct LoadKey: Hashable {
        let itemID: String
        let wantsFile: Bool
    }

    private var wantsFile: Bool { kind != .standard || holdsFile }

    private var content: Content {
        guard wantsFile else { return .editor }
        switch load.state {
        case .loading: return .reading
        case .none: return kind == .standard ? .editor : .problem
        case .failed: return .problem
        case .ready(let url):
            let refined = kind.refined(by: UTType(filenameExtension: url.pathExtension))
            return refined == .standard ? .editor : .viewer(url, refined)
        }
    }

    var body: some View {
        Group {
            switch content {
            case .editor:
                editor
            case .reading:
                ProgressView(ItemWords.readingFile).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .problem:
                if inBin {
                    ViewerProblem(hint: ItemWords.fileShowsWhenPutBack)
                } else {
                    ViewerProblem()
                }
            case .viewer(let url, let kind):
                viewer(url, kind)
            }
        }
        .task(id: LoadKey(itemID: itemID, wantsFile: wantsFile)) {
            load.discard()
            if wantsFile { await load.load(itemID, from: files) }
        }
        .onDisappear { load.discard() }
    }

    @ViewBuilder private func viewer(_ url: URL, _ kind: ItemPageKind) -> some View {
        switch kind {
        case .standard: EmptyView()
        case .picture: PictureViewer(url: url)
        case .pdf: PDFViewer(url: url)
        case .webPage: WebPageViewer(url: url)
        case .audio:
            AudioViewer(
                url: url, title: RowText.name(row), recorded: ItemWords.recordedOn(ItemFacts.when(row.occurred)))
        case .video: VideoViewer(url: url)
        }
    }
}
