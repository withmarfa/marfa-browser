import BrowserCore
import BrowserDesign
import QuickLook
import SwiftUI

/// The main window: the optional sidebar and the page beside it.
struct ShellWindow: View {
    let model: ShellModel
    let homeAttention: @MainActor () -> AnyView
    @Environment(\.openWindow) private var openWindow
    @State private var searchText = ""
    @FocusState private var searchFocused: Bool

    var body: some View {
        NavigationSplitView(columnVisibility: columns) {
            SidebarView(model: model)
                .navigationSplitViewColumnWidth(PartSize.sidebar)
        } detail: {
            // One container for the notice and the list's selection bar, which float over the same page. An inset,
            // not a bar, so the page under them keeps no scroll edge effect and its rows show at full strength.
            GlassEffectContainer {
                PageView(model: model, homeAttention: homeAttention)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        NoticeBar(model: model)
                    }
            }
            // The notice moves the page's inset, so the page and the notice move together.
            .motion(value: model.notice)
            .navigationTitle(WindowTitle.text(for: model))
            .toolbar { ShellToolbar(model: model) }
        }
        // The title stays the window's, for the Window menu, Mission Control and tabs, but not in the bar.
        .toolbar(removing: .title)
        .searchable(text: $searchText, placement: .toolbar, prompt: Text(DesignWords.search))
        .searchFocused($searchFocused)
        .onSubmit(of: .search) { model.go(to: .search(searchText)) }
        .onChange(of: searchText) { _, text in
            if case .search = model.place {
            } else if !text.isEmpty {
                model.go(to: .search(""))
            }
            model.search(text)
        }
        .onChange(of: model.place) { _, place in
            model.rememberPlace()
            if case .search(let text) = place {
                if text != searchText, !text.isEmpty { searchText = text }
            } else {
                searchText = ""
            }
        }
        .focusedSceneValue(\.shell, model)
        // The command list holds no Marfa text, so a quit closes it. The other sheets still refuse a quit: the quit
        // saves their fields first, or the delete sheet's delete is under way.
        .sheet(isPresented: Bindable(model).commandListShown) {
            CommandListView(model: model).presentationPreventsAppTermination(false)
        }
        // Escape dismisses a sheet through its binding without running Cancel, so these bindings cancel the sheet.
        .sheet(item: model.dismissing(\.nameSheet)) { NameSheet(shell: model, kind: $0) }
        .sheet(item: Bindable(model).tagSheet) { TagSheet(shell: model, target: $0) }
        .sheet(item: model.dismissing(\.changeTypeTarget)) { ChangeTypeSheet(shell: model, target: $0) }
        .sheet(isPresented: deleting, onDismiss: { model.progressSheetDismissed() }) {
            DeleteProgressSheet(model: model)
        }
        .alert(
            Words.confirmTitle(model.confirmation), isPresented: confirming, presenting: model.confirmation
        ) { confirmation in
            Button(Words.cancel, role: .cancel) {}
            Button(Words.confirmButton(confirmation), role: .destructive) {
                Task { await model.confirm(confirmation) }
            }
        } message: { confirmation in
            Text(Words.confirmMessage(confirmation, names: model.typeNames))
        }
        // A quit ends the question as Cancel does, rather than being refused without a word.
        .dialogPreventsAppTermination(false)
        .quickLookPreview(Bindable(model).previewURL)
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            Task { await model.addFiles(files) }
            return true
        }
        .task { await model.openStartPlace() }
        .task { await model.loadCatalog() }
        .task { model.sync() }
        .task { await model.keepSidebarCounts() }
        .task { await model.heldChanges.run() }
        .onChange(of: model.navigation.place) { model.sync() }
        .onChange(of: model.navigation.openItemID) { model.sync() }
        .onChange(of: model.navigation.openRequest) { model.sync() }
        .onChange(of: model.pendingWindow) { _, value in
            guard let value else { return }
            model.pendingWindow = nil
            openWindow(value: value)
        }
        .onChange(of: model.link) { _, link in
            if link == .online { Task { await model.loadCatalog() } }
        }
        .frame(minWidth: 640, minHeight: 420)
    }

    private var columns: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: { model.sidebarVisible ? .all : .detailOnly },
            set: { model.sidebarVisible = $0 != .detailOnly })
    }

    private var deleting: Binding<Bool> {
        Binding(get: { model.deleteProgress != nil }, set: { _ in })
    }

    private var confirming: Binding<Bool> {
        Binding(get: { model.confirmation != nil }, set: { if !$0 { model.confirmation = nil } })
    }
}

/// How far a long delete has got, with a way to stop it.
struct DeleteProgressSheet: View {
    let model: ShellModel

    var body: some View {
        let progress = model.deleteProgress ?? .init(stage: .reading, done: 0, total: 1)
        VStack(alignment: .trailing, spacing: Spacing.step16) {
            ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1))) {
                Text(Words.deleteProgressTitle(progress.stage))
            } currentValueLabel: {
                Text(Words.deleteProgressCount(progress.done, of: progress.total))
            }
            Button(Words.cancel, role: .cancel) { model.cancelDelete() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(Spacing.step24)
        .frame(width: PartSize.emptyDetail)
        .interactiveDismissDisabled()
        .onAppear { model.progressSheetAppeared() }
    }
}

/// The title of the window: where the browser is.
@MainActor
enum WindowTitle {
    static func text(for model: ShellModel) -> String {
        switch model.place {
        case .home: Words.home
        case .allItems:
            model.narrowing.types.count == 1 ? model.typeNames.plural(model.narrowing.types[0]) : Words.allItems
        case .library: Words.library
        case .feed: Words.feed
        case .bin: Words.bin
        case .type(let id): model.typeNames.plural(id)
        case .tag(let name): name
        case .view(let id): model.savedViews.first { $0.id == id }?.title ?? Words.items
        case .collection: Words.items
        case .search: Words.search
        case .yourMarfa: Words.yourMarfa
        }
    }
}
