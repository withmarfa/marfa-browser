import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI
import UniformTypeIdentifiers

/// What the item page needs from outside it.
struct ItemPageContext {
    let panes: PaneProviders
    let files: any ItemFileAccess
    /// Reads what the page shows beyond the item's row, and says when the links it shows may have changed.
    let reader: any ItemReading & ItemCounting
    /// Names the fields an item's title and text are held in, for the text of an item opened in the Bin.
    let forms: any ItemMaking
    let types: TypeNames
    let actions: ItemPageActions
    /// What changes the item's properties and tags.
    let editing: PanelEditing
    /// Whether a saved web page loads its pictures from websites.
    let webPictures: WebPictureLoading
    /// Where the item's title takes the keyboard as its page first shows, for an item just added from its title.
    var titleCaret: Range<Int>?
}

/// The open item: its bar, its page and its panel.
///
/// The page is the editor from the pane provider for a note or any type with no page of its own, and a viewer for a
/// picture, PDF, web page, recording or video. An item opened in the Bin has its title and text to read, with no
/// editor. An item deleted elsewhere is a state the page says, not a fault: the editor is taken away so nothing is
/// saved into an item that is no longer there.
struct ItemPageView: View {
    let watcher: ItemWatcher
    let context: ItemPageContext
    /// Whether the item sits beside the list, where the item can be closed.
    let besideList: Bool
    @Binding var panelShown: Bool
    /// Whether the panel shows its tag picker, which another item does not keep.
    @State private var tagPickerShown = false
    @State private var detail = ItemDetailModel()
    @State private var fileFacts = ItemFileFactsModel()
    @State private var favourite = FavouriteToggle()
    /// The item whose editor this page has shown.
    @State private var editorOpenFor: String?
    /// The item's title while its page has scrolled its heading out of view, which the bar then shows.
    @State private var scrolledTitle: String?
    /// The editor the panel's outline goes to headings in.
    @State private var outline = OutlineTarget()

    var body: some View {
        let status = watcher.status
        VStack(spacing: 0) {
            if let row = watcher.row {
                bar(for: row)
            } else if case .loading = status {
                placeholderBar
            }
            page(status).clearOfFloatingPanel()
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .readsScrolledItemTitle(into: $scrolledTitle)
        .modifier(PanelPlacement(isShown: $panelShown) { panel })
        // A value typed in the panel is saved when its item is no longer shown; one that cannot be is set aside.
        .onChange(of: watcher.itemID) { [edits = context.editing.properties] in
            tagPickerShown = false
            Task { await edits.leave() }
        }
        .onDisappear { [edits = context.editing.properties] in Task { await edits.leave() } }
        .task(id: DetailKey(itemID: watcher.itemID, updated: watcher.row?.updated, basis: detailBasis)) {
            guard let row = watcher.row, let basis = detailBasis else { return }
            let lineage = ItemPageKind.lineage(of: row.type, in: context.types)
            let names =
                ItemProperties.names(for: row.type, lineage: lineage, in: context.types)
                + ItemFileFacts.names(for: lineage)
            await detail.refresh(basis, properties: names, from: context.reader)
        }
    }

    /// What a new read of the item's detail follows: the item, and the row changing under it.
    ///
    /// Only the item's `updated` time is left out of the basis, so a save of its text waits to be read again.
    // periphery:ignore - Equality compares each field, which tells SwiftUI when to run again.
    private struct DetailKey: Hashable {
        var itemID: String
        var updated: Date?
        var basis: ItemDetailModel.Basis?
    }

    private var detailBasis: ItemDetailModel.Basis? {
        watcher.row.map { ItemDetailModel.Basis(itemID: $0.id, type: $0.type, tags: $0.tags) }
    }

    // MARK: Bar

    private func bar(for row: ItemRow) -> some View {
        let look = ItemTypeLook(type: row.type, in: context.types)
        let holdsFile = ItemPageKind.holdsFile(type: row.type, in: context.types)
        let actions = context.actions
        let togglePanel: @MainActor () -> Void = { panelShown.toggle() }
        let toggleStar: @MainActor @Sendable () -> Void = { [self] in toggleFavourite() }
        let isFavourite = favourite.isOn(row.id, read: detail.detail(for: row.id)?.isFavourite)
        let files = actions.fileCommands
        let file = files.openFile
        return ItemBar(
            name: Text(verbatim: holdsFile ? RowText.name(row) : look.name),
            // A file's bar names the file already.
            scrolledTitle: holdsFile ? nil : scrolledTitle, archived: row.state == .archived,
            isFavourite: isFavourite ?? false,
            panelIsShown: panelShown, onFavourite: isFavourite == nil ? nil : toggleStar,
            onPanel: togglePanel,
            onClose: besideList ? actions.close : nil
        ) {
            TypeIcon(look.icon, family: look.family)
        } menu: {
            let wantsFile = holdsFile || ItemPageKind.of(type: row.type, in: context.types).isViewer
            let entries = Self.menuEntries(
                for: row, actions: actions, holdsFile: wantsFile, prints: file?.prints == true)
            ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                switch entry {
                case .copyLink: CommandItem(.copyLink, action: actions.copyLink)
                case .share:
                    if let link = actions.shareLink {
                        ShareLink(item: link) { Label(Words.share.string, systemImage: Symbol.share.systemName) }
                    }
                case .openInNewWindow:
                    if let openInWindow = actions.openInWindow {
                        CommandItem(.openInNewWindow, action: openInWindow)
                    }
                case .openWith: OpenWithMenu(file: file, commands: files, symbol: .openWith)
                case .saveCopy:
                    Button {
                        if let file { files.saveCopy(of: file) }
                    } label: {
                        Label(Words.saveCopy.string, systemImage: Symbol.saveCopy.systemName)
                    }
                    .disabled(file == nil)
                case .print:
                    Button {
                        if let file { files.print(file) }
                    } label: {
                        Label(Words.print.string, systemImage: Symbol.print.systemName)
                    }
                case .divider: Divider()
                case .moveToLibrary: CommandItem(.moveToLibrary) { actions.setTier(.library) }
                case .moveToFeed: CommandItem(.moveToFeed) { actions.setTier(.feed) }
                case .unarchive: CommandItem(.unarchive) { actions.setArchived(false) }
                case .archive: CommandItem(.archive) { actions.setArchived(true) }
                case .moveToBin:
                    if let moveToBin = actions.moveToBin { CommandItem(.moveToBin, action: moveToBin) }
                case .restore: CommandItem(.restore, action: actions.restore)
                case .deleteForGood:
                    if let deleteForGood = actions.deleteForGood { CommandItem(.delete, action: deleteForGood) }
                }
            }
        }
    }

    /// One line of the bar's More menu.
    enum MenuEntry: Hashable {
        case copyLink, share, openInNewWindow, divider
        case openWith, saveCopy, print
        case moveToLibrary, moveToFeed, unarchive, archive, moveToBin
        case restore, deleteForGood
    }

    /// The lines of the More menu for `row`, in order, by what the item's state allows (``ShellModel/allows(_:for:)``).
    ///
    /// An item in the Bin is offered Restore and Delete, and nothing that changes it. An item that holds a file is
    /// offered Open With and Save a Copy, which are dimmed until its page shows the file, and Print once the file
    /// shown `prints`.
    static func menuEntries(
        for row: ItemRow, actions: ItemPageActions, holdsFile: Bool, prints: Bool
    ) -> [MenuEntry] {
        var entries: [MenuEntry] = [.copyLink]
        if actions.shareLink != nil { entries.append(.share) }
        if actions.openInWindow != nil { entries.append(.openInNewWindow) }
        if holdsFile {
            entries += [.divider, .openWith, .saveCopy]
            if prints { entries.append(.print) }
        }
        if ShellModel.allows(.restore, for: row) {
            entries += [.divider, .restore]
            if actions.deleteForGood != nil { entries += [.divider, .deleteForGood] }
            return entries
        }
        let toLibrary = row.tier == .feed && ShellModel.allows(.keepInLibrary, for: row)
        let toFeed = row.tier == .library && ShellModel.allows(.moveToFeed, for: row)
        let unarchive = ShellModel.allows(.unarchive, for: row)
        let archive = ShellModel.allows(.archive, for: row)
        if toLibrary || toFeed || unarchive || archive { entries.append(.divider) }
        if toLibrary { entries.append(.moveToLibrary) }
        if toFeed { entries.append(.moveToFeed) }
        if unarchive {
            entries.append(.unarchive)
        } else if archive {
            entries.append(.archive)
        }
        if actions.moveToBin != nil, ShellModel.allows(.moveToBin, for: row) { entries += [.divider, .moveToBin] }
        return entries
    }

    /// Adds the item to the favourites or takes it out, as the star stands now, then reads its tags again.
    private func toggleFavourite() {
        let itemID = watcher.itemID
        let read = detail.detail(for: itemID)?.isFavourite
        let reader = context.reader
        let setFavourite = context.actions.setFavourite
        let detail = detail
        let favourite = favourite
        Task {
            await favourite.toggle(
                itemID, read: read, set: { await setFavourite($0) }, reload: { await detail.reload(from: reader) })
        }
    }

    /// The bar of an item that has not arrived: what it is, its panel and its close are not known yet.
    private var placeholderBar: some View {
        let nothing: @MainActor () -> Void = {}
        return ItemBar(
            name: Text(verbatim: Words.item.string), isFavourite: false, panelIsShown: false, onFavourite: nil,
            onPanel: nothing, onClose: besideList ? context.actions.close : nil
        ) {
            TypeIcon(nil, family: .of(type: "", ancestors: []))
        } menu: {
            CommandItem(.copyLink, action: context.actions.copyLink)
        }
    }

    // MARK: Page

    @ViewBuilder private func page(_ status: ItemWatcher.Status) -> some View {
        switch status {
        case .loading:
            if watcher.hasNotArrived {
                NotHereYet()
            } else {
                LoadingSpinner(Text(verbatim: Words.reading.string))
            }
        case .missing:
            EmptyState(
                Text(verbatim: Words.itemGone.string),
                detail: Text(verbatim: Self.goneDetail(for: watcher.itemID, editorOpenFor: editorOpenFor)),
                actionTitle: Text(verbatim: Words.closeItem.string), actionSymbol: nil, onAction: context.actions.close)
        case .present(let row), .inBin(let row):
            let inBin: Bool = if case .inBin = status { true } else { false }
            let itemID = watcher.itemID
            VStack(spacing: 0) {
                if case .inBin = status { binNote }
                if let original = detail.detail(for: row.id)?.conflictedCopyOf { conflictedCopyNote(original) }
                ItemFileHost(
                    itemID: row.id, kind: ItemPageKind.of(type: row.type, in: context.types), row: row,
                    holdsFile: ItemPageKind.holdsFile(type: row.type, in: context.types),
                    inBin: inBin, files: context.files, reader: context.reader, forms: context.forms, facts: fileFacts,
                    fileCommands: context.actions.fileCommands,
                    openItem: context.actions.openItem, webPictures: context.webPictures
                ) {
                    // One editor for both states, so an item moved to the Bin while open keeps its editor and the
                    // text typed into it.
                    if Self.showsEditor(for: itemID, inBin: inBin, editorOpenFor: editorOpenFor) {
                        context.panes.editor(itemID, heading(for: row).lines(titleCaret: context.titleCaret))
                            .id(itemID)
                            .environment(\.outlineTarget, outline)
                            .onAppear { editorOpenFor = itemID }
                    } else if inBin {
                        BinnedItemText(
                            row: row, line: heading(for: row).lineText(), reader: context.reader,
                            forms: context.forms)
                    }
                }
            }
        }
    }

    /// Whether the page shows the editor for `itemID`.
    ///
    /// An item in the Bin has nothing to edit, so one opened there gets no editor. An item moved to the Bin while its
    /// editor is open keeps that editor, which holds what the person typed and saves it once the item is restored.
    static func showsEditor(for itemID: String, inBin: Bool, editorOpenFor: String?) -> Bool {
        !inBin || editorOpenFor == itemID
    }

    /// What the page says of `itemID` once it is gone: an editor it showed has gone with it, and put any text it
    /// could not save in a file, which its report names.
    static func goneDetail(for itemID: String, editorOpenFor: String?) -> String {
        editorOpenFor == itemID ? Words.itemGoneTextKept.string : Words.itemGoneHint.string
    }

    /// What the heading shows under the title for `row`, from its kind and the properties the page has read.
    private func heading(for row: ItemRow) -> ItemHeadingChoice {
        ItemHeadingChoice.of(
            row, lineage: ItemPageKind.lineage(of: row.type, in: context.types),
            kind: ItemPageKind.of(type: row.type, in: context.types),
            properties: detail.detail(for: row.id)?.properties ?? [:])
    }

    private var binNote: some View {
        Notices {
            Notice(
                Text(verbatim: Words.itemInBin.string), actionTitle: Text(DesignWords.restore),
                onAction: context.actions.restore)
        }
        .padding(.horizontal, Spacing.step16)
        .padding(.bottom, Spacing.step8)
    }

    // MARK: Panel

    @ViewBuilder private var panel: some View {
        if let row = watcher.row {
            let read = detail.detail(for: row.id)
            let facts = ItemFileFacts.facts(properties: read?.properties ?? [:], pages: fileFacts.pages)
            ItemPanelContents(
                row: row, lineage: ItemPageKind.lineage(of: row.type, in: context.types), types: context.types,
                detail: read, fileFacts: facts, setTier: context.actions.setTier,
                openItem: context.actions.openItem, outline: outline,
                editing: row.state == .trashed ? nil : context.editing,
                reload: { [detail, reader = context.reader] in
                    await detail.reload(from: reader)
                }, pickerShown: $tagPickerShown)
        }
    }
}

/// Puts the panel on the page: floating over it, or in the system's inspector once the desk is wide.
///
/// Both are always in the page, one of them empty, so the page under them keeps its state when the window is
/// resized across the width where the panel changes place.
private struct PanelPlacement<PanelContent: View>: ViewModifier {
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
                // Only turning the panel on or off moves it; crossing the wide desk's width swaps it at once.
                .motion(value: isShown)
            }
            .fixedPanel(isPresented: Binding(get: { isShown && isFixed }, set: { if isFixed { isShown = $0 } })) {
                panel
            }
            // Measured outside the inspector, so the width does not shrink when the fixed panel opens.
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }, action: { pageWidth = $0 })
    }
}

/// An item opened before it has arrived on this Mac.
struct NotHereYet: View {
    var body: some View {
        PageColumn(.reading) {
            Text(verbatim: Words.notOnThisMacYet.string)
                .textStyle(.largeTitle)
                .padding(.top, Spacing.step32)
            Advice(Text(verbatim: Words.opensWhenItArrives.string), symbol: .sync)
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
    let reader: any ItemReading
    let forms: any ItemMaking
    let facts: ItemFileFactsModel
    /// Told the file the page shows, for the file commands.
    let fileCommands: ItemFileCommands
    let openItem: ((String) -> Void)?
    let webPictures: WebPictureLoading
    @ViewBuilder let editor: Editor
    @State private var load = ItemFileLoad()

    /// What the page shows now.
    enum Content: Equatable {
        case editor
        case reading
        case problem
        case conversation
        case table
        case viewer(URL, ItemPageKind)
    }

    // periphery:ignore - Equality compares each field, which tells SwiftUI when to run again.
    private struct LoadKey: Hashable {
        let itemID: String
        let wantsFile: Bool
    }

    private var wantsFile: Bool { kind.isViewer || holdsFile }

    private var content: Content { Self.content(kind: kind, wantsFile: wantsFile, state: load.state) }

    /// The page for the item's kind and the state of its file: a file with no viewer never gets the editor.
    static func content(kind: ItemPageKind, wantsFile: Bool, state: ItemFileLoad.State) -> Content {
        if kind == .conversation { return .conversation }
        if kind == .table { return .table }
        guard wantsFile else { return .editor }
        switch state {
        case .loading: return .reading
        case .none, .failed: return .problem
        case .ready(let url):
            return .viewer(url, kind.refined(by: UTType(filenameExtension: url.pathExtension)))
        }
    }

    var body: some View {
        Group {
            switch content {
            case .editor:
                editor
            case .reading:
                LoadingSpinner(Text(verbatim: Words.readingFile.string))
            case .problem:
                if inBin {
                    ViewerProblem(hint: Words.fileShowsWhenRestored.string)
                } else {
                    ViewerProblem()
                }
            case .conversation:
                ConversationPage(row: row, reader: reader, openItem: openItem)
            case .table:
                TableItemPage(row: row, inBin: inBin, reader: reader, forms: forms)
            case .viewer(let url, let kind):
                viewer(url, kind)
            }
        }
        .task(id: LoadKey(itemID: itemID, wantsFile: wantsFile)) {
            load.discard()
            facts.reset()
            if wantsFile { await load.load(itemID, from: files) }
        }
        .onChange(of: content, initial: true) { _, content in
            if case .viewer(let url, let kind) = content {
                fileCommands.show(ShownFile(itemID: itemID, url: url, kind: kind))
            } else {
                fileCommands.show(nil)
            }
        }
        .onDisappear {
            load.discard()
            fileCommands.stopShowing(itemID)
        }
    }

    /// Asks which app to open the file with, for the information page's Open With… button.
    private func openWith(_ url: URL, _ kind: ItemPageKind) -> @MainActor () -> Void {
        let file = ShownFile(itemID: itemID, url: url, kind: kind)
        return { fileCommands.chooseApp(for: file) }
    }

    @ViewBuilder private func viewer(_ url: URL, _ kind: ItemPageKind) -> some View {
        switch kind {
        case .standard, .conversation, .table: EmptyView()
        case .picture: PictureViewer(url: url)
        case .pdf: PDFViewer(url: url, facts: facts)
        case .webPage: WebPageViewer(url: url, pictures: webPictures)
        case .audio:
            AudioViewer(
                url: url, title: RowText.name(row),
                recorded: ItemHeadingChoice(line: .recorded(row.occurred)).lineText(),
                itemID: itemID, reader: reader, files: files)
        case .video: VideoViewer(url: url)
        case .textFile: TextFileViewer(url: url, openWith: openWith(url, kind))
        case .fileInfo: FileInfoPage(url: url, openWith: openWith(url, kind))
        }
    }
}
