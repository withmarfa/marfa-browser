import BrowserCore
import BrowserDesign
import SwiftUI

/// The main window: the bar and the page on the desk.
struct ShellWindow: View {
    let model: ShellModel
    let homeAttention: @MainActor () -> AnyView
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        // One container for the notice and the list's selection bar, which float over the same page. An inset, not a
        // bar, so the page under them keeps no scroll edge effect and its rows show at full strength.
        GlassEffectContainer {
            PageView(model: model, homeAttention: homeAttention)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    NoticeBar(model: model)
                }
        }
        // The notice moves the page's inset, so the page and the notice move together.
        .motion(value: model.notice)
        .windowChrome(model: model, title: WindowTitle.text(for: model))
        .palette(model: model)
        .givesTheKeyboardBack(model: model)
        .takesHandedRequests(model: model)
        .quickAdd(host: model.quickAddHost)
        .addFiles(model.sheets)
        .onChange(of: model.place) { model.rememberPlace() }
        .focusedSceneValue(\.shell, model)
        .environment(\.findTarget, model.findTarget)
        // Escape dismisses a sheet through its binding without running Cancel, so these bindings cancel the sheet.
        .sheet(item: model.sheets.dismissing(\.nameSheet)) { NameSheet(sheets: model.sheets, kind: $0) }
        .sheet(item: Bindable(model.sheets).tagSheet) { TagSheet(sheets: model.sheets, target: $0) }
        .sheet(item: model.sheets.dismissing(\.changeTypeTarget)) {
            ChangeTypeSheet(sheets: model.sheets, target: $0)
        }
        .deleteDialogs(model.deletes, catalog: model.marfa.catalog)
        .quickLookPanel(model.quickLook)
        // A drop while files are being added is refused, so it is never taken and then lost.
        .dropDestination(for: URL.self) { urls, _ in
            return model.sheets.takeDroppedFiles(urls)
        }
        // The editor's text takes its own drops, and hands on every drop of files but pictures.
        .environment(
            \.addDroppedFiles, DroppedFilesAction { [sheets = model.sheets] files in sheets.takeDroppedFiles(files) }
        )
        .task { await model.openStartPlace() }
        .task { model.sync() }
        .onChange(of: model.navigation.place) { model.sync() }
        .onChange(of: model.marfa.catalog.savedViews) { model.settleViews() }
        .onChange(of: model.navigation.openItemID) { model.sync() }
        .onChange(of: model.navigation.openRequest) { model.sync() }
        .onChange(of: model.page.goneOpenItemID) { model.page.dropGoneOpenItemFromSelection() }
        .onChange(of: model.openCollectionID, initial: true) { model.showCollectionInstead() }
        .onChange(of: model.pendingWindow) { _, value in
            guard let value else { return }
            model.pendingWindow = nil
            openWindow(value: value)
        }
        .scaledFrame(minWidth: ShellWindow.minimumSize.width)
        .frame(minHeight: ShellWindow.minimumSize.height)
    }

    /// The least a main window is, which the bar fits with its places folded and the field at its least.
    nonisolated static let minimumSize = CGSize(width: 640, height: 420)
}

/// The question a delete asks and the progress sheet of a long one, for a window whose deletes `deletes` runs.
private struct DeleteDialogs: ViewModifier {
    let deletes: DeleteFlow
    /// The catalog the question names types from.
    let catalog: MarfaCatalog

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: deleting, onDismiss: { deletes.progressSheetDismissed() }) {
                DeleteProgressSheet(deletes: deletes)
            }
            .alert(
                Words.confirmTitle(deletes.confirmation), isPresented: confirming, presenting: deletes.confirmation
            ) { confirmation in
                Button(Words.cancel.string, role: .cancel) {}
                Button(Words.confirmButton(confirmation), role: .destructive) {
                    Task { await deletes.confirm(confirmation) }
                }
            } message: { confirmation in
                Text(Words.confirmMessage(confirmation, names: catalog.typeNames))
            }
            // A quit ends the question as Cancel does, rather than being refused without a word.
            .dialogPreventsAppTermination(false)
    }

    private var deleting: Binding<Bool> {
        Binding(get: { deletes.deleteProgress != nil }, set: { _ in })
    }

    private var confirming: Binding<Bool> {
        Binding(get: { deletes.confirmation != nil }, set: { if !$0 { deletes.confirmation = nil } })
    }
}

extension View {
    /// Shows the delete question and the progress of a long delete, which `deletes` runs, naming types from `catalog`.
    func deleteDialogs(_ deletes: DeleteFlow, catalog: MarfaCatalog) -> some View {
        modifier(DeleteDialogs(deletes: deletes, catalog: catalog))
    }
}

/// How far a long delete has got, with a way to stop it.
struct DeleteProgressSheet: View {
    let deletes: DeleteFlow

    var body: some View {
        let progress = deletes.deleteProgress ?? .init(stage: .reading, done: 0, total: 1)
        VStack(alignment: .trailing, spacing: Spacing.step16) {
            // A wait for the copy has no count to fill: the bar runs without one.
            ProgressView(
                value: progress.stage == .waiting ? nil : Double(progress.done), total: Double(max(progress.total, 1))
            ) {
                Text(Words.deleteProgressTitle(progress.stage))
            } currentValueLabel: {
                Text(Words.deleteProgressCount(progress.done, of: progress.total))
            }
            Button(Words.cancel.string, role: .cancel) { deletes.cancelDelete() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(Spacing.step24)
        .scaledFrame(width: PartSize.emptyDetail)
        .interactiveDismissDisabled()
        // The quit waits for the delete instead (`DeleteFlow.isDeleting`), so the sheet never refuses it.
        .presentationPreventsAppTermination(false)
        .onAppear { deletes.progressSheetAppeared() }
    }
}

/// The title of the window: the item open in it, or else where the browser is.
@MainActor
enum WindowTitle {
    static func text(for model: ShellModel) -> String {
        model.page.watcher?.row.map(RowText.name) ?? place(for: model)
    }

    /// The name of where the browser is, which a list's page title and its accessibility label take.
    static func place(for model: ShellModel) -> String {
        let names = model.marfa.catalog.typeNames
        return switch model.place {
        case .home: Words.home.string
        case .allItems:
            model.page.narrowing.types.count == 1
                ? names.shownPlural(model.page.narrowing.types[0]) : Words.allItems.string
        case .library: Words.library.string
        case .feed: Words.feed.string
        case .bin: Words.bin.string
        case .type(let id): names.shownPlural(id)
        case .tag(let name): name
        case .view(let id): model.marfa.catalog.savedViews.first { $0.id == id }?.title ?? Words.items.string
        case .views: DesignWords.views.string
        case .collection:
            model.page.collectionName.isEmpty ? names.label(BarPlace.collectionType) : model.page.collectionName
        case .yourMarfa: Words.yourMarfa.string
        }
    }
}

/// What every main window has round its page: its title for the Window menu, Mission Control and tabs, and its bar.
///
/// With the Standard bar the window keeps no toolbar: SwiftUI takes it away when it has no item, and the bar is drawn
/// on the desk. With the Native bar the toolbar holds the bar's controls, with no background of its own. Either way
/// the title is the window's only, not the bar's.
private struct WindowChrome: ViewModifier {
    let model: ShellModel?
    let title: String
    @Environment(\.windowBar) private var windowBar

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .toolbar {
                if windowBar == .native { NativeToolbar(model: model) }
            }
            .toolbar(removing: .title)
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
    }
}

extension View {
    /// Gives a main window its title and its bar.
    func windowChrome(model: ShellModel?, title: String) -> some View {
        modifier(WindowChrome(model: model, title: title))
    }
}

extension BrowserShell {
    /// How much of the screen's room a new main window takes, across and down.
    static let windowShare = CGSize(width: 0.89, height: 0.94)

    /// The size a new main window opens at: most of the room the screen leaves for windows, and never less than the
    /// window's least.
    ///
    /// On a 16-inch display at More Space that is about 1,830 by 1,250.
    ///
    /// - Parameter visible: The room the screen leaves for windows, without the menu bar and the Dock.
    public static func defaultWindowSize(in visible: CGSize) -> CGSize {
        CGSize(
            width: max((visible.width * windowShare.width).rounded(), ShellWindow.minimumSize.width),
            height: max((visible.height * windowShare.height).rounded(), ShellWindow.minimumSize.height))
    }
}

extension View {
    /// Gives the keyboard back as the palette or Quick Add closes, as `ShellModel.overlayClosed()` decides.
    func givesTheKeyboardBack(model: ShellModel) -> some View {
        modifier(GivesTheKeyboardBack(model: model))
    }
}

private struct GivesTheKeyboardBack: ViewModifier {
    let model: ShellModel
    @State private var probe = WindowProbe.View()

    func body(content: Content) -> some View {
        content
            .background(WindowProbe(view: probe))
            .onAppear {
                let probe = probe
                model.keyboard.window = { [weak probe] in probe?.window }
            }
            .onChange(of: model.overlayIsOpen) { _, isOpen in
                if !isOpen { model.overlayClosed() }
            }
    }
}
