import BrowserCore
import BrowserDesign
import SwiftUI

/// The editor for one item: its heading above its text, with the formatting bar floating at the foot.
struct EditorPane: View {
    let itemID: String
    /// What the heading shows under the title, which the shell chooses.
    let heading: ItemHeadingLines
    let documents: any ItemDocumentSource
    let unsavedText: UnsavedText
    let preferences: AppPreferences
    let navigation: NavigationHub
    let links: any ItemLinkSource
    let rescue: TextRescue
    let reports: UnkeptTextReports?

    @State private var slot = EditorSlot<EditorModel>()

    var body: some View {
        Group {
            if let model = slot.editor {
                EditorContent(model: model, heading: heading, preferences: preferences, unsavedText: unsavedText)
            } else {
                LoadingSpinner()
            }
        }
        .task(id: itemID) {
            await slot.open {
                guard let folder = ItemEditor.pageFolder else { return nil }
                return EditorModel(
                    folder: folder, document: documents.document(for: itemID), unsavedText: unsavedText, links: links,
                    navigation: navigation, rescue: rescue, preferences: preferences, reports: reports)
            }
        }
        .onDisappear { slot.clear() }
    }
}

private struct EditorContent: View {
    @Bindable var model: EditorModel
    @Environment(\.outlineTarget) private var outlineTarget
    let heading: ItemHeadingLines
    let preferences: AppPreferences
    let unsavedText: UnsavedText
    @Environment(\.findTarget) private var findTarget

    var body: some View {
        let session = model.session
        // SwiftUI asks this at the start of a quit, before the app's delegate, and a Close there would quit with no
        // flush. The app's Quit command sets `quitting` first, so the quit's alert asks instead.
        let asksOnClose = session.hasTextNotKept && !unsavedText.quitting
        Group {
            switch session.phase {
            case .opening:
                LoadingSpinner()
            case .notHereYet:
                EmptyState(
                    Text("Not on This Mac Yet", bundle: .module),
                    detail: Text(
                        "This item hasn’t reached this Mac yet. It shows here once your Marfa has finished filling it.",
                        bundle: .module))
            case .unavailable(let reason):
                EmptyState(Text("Can’t Open This Item", bundle: .module), reason: Text(verbatim: reason))
            case .gone where !session.canEdit:
                EmptyState(
                    Text("Item Not Found", bundle: .module),
                    detail: Text("This item was deleted, or it isn’t on this Mac.", bundle: .module))
            case .inBin where !session.canEdit:
                EmptyState(
                    Text("Item in the Bin", bundle: .module),
                    detail: Text("This item is in the Bin. It opens here if it’s restored.", bundle: .module))
            case .ready, .gone, .inBin:
                editor
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) { notices }
        .task { await watchForeground() }
        .confirmationDialog(
            String(localized: "Open Which Item?", bundle: .module),
            isPresented: Binding(get: { !model.linkChoices.isEmpty }, set: { if !$0 { model.linkChoices = [] } })
        ) {
            ForEach(model.linkChoices, id: \.id) { item in
                Button(item.title.isEmpty ? String(localized: "Untitled", bundle: .module) : item.title) {
                    model.open(item)
                }
            }
        } message: {
            Text("More than one item has that name.", bundle: .module)
        }
        // A quit ends the choice as a dismissal does, and opens nothing.
        .dialogPreventsAppTermination(false)
        .dismissalConfirmationDialog(
            Text("Close Without Saving to This Item?", bundle: .module),
            shouldPresent: asksOnClose
        ) {
            // Close acknowledges nothing: the window closes, and the report after it names each file.
            Button(String(localized: "Close", bundle: .module), role: .destructive) {}
            Button(String(localized: "Cancel", bundle: .module), role: .cancel) {}
        } message: {
            Text(verbatim: EditorSession.closeMessage)
        }
    }

    /// The column the heading and the text share, as wide as the Editor settings say.
    private var column: PageWidth { preferences.editorPageWidth.column }

    /// The room above the title: the page's own, or none under the advice, which keeps that room above itself.
    private var headingTop: CGFloat { model.session.readOnly ? 0 : PageTop.item.inset }

    /// What the page draws of the heading, from the lines the shell chose.
    private var pageHeading: EditorHeading {
        EditorHeading(
            hasTitle: model.session.hasTitleField, placeholder: String(localized: "Title", bundle: .module),
            lines: heading, topInset: Double(headingTop), checksSpelling: preferences.checksSpelling)
    }

    /// The page draws the heading and the text in one column and scrolls them as one.
    ///
    /// So the title scrolls away with the text. Only the advice stays put above it.
    private var editor: some View {
        let place = model.controller.headingPlace
        return PageContainer(column, top: .flush) {
            if model.session.readOnly {
                Advice(
                    Text(
                        "A connector keeps this item, so it’s meant to be read only. You can still edit it.",
                        bundle: .module)
                )
                .padding(.top, PageTop.item.inset)
                .padding(.bottom, Spacing.step24)
            }
        } scrolling: {
            EditorWebView(controller: model.controller)
                // The panel's outline goes to headings only in the text that shows.
                .onAppear { outlineTarget?.show(model.controller) }
                .onDisappear { outlineTarget?.remove(model.controller) }
                .overlay(alignment: .top) {
                    // `ItemHeading` always has a title, so a heading without one waits for the page's.
                    if !place.isDrawn, model.session.hasTitleField { headingStandIn }
                }
        }
        .bottomBar {
            FormattingBar(controller: model.controller, preferences: preferences)
                .disabled(model.leaving)
        }
        .scrolledItemTitle(place.titleIsVisible || !model.session.hasTitleField ? nil : model.session.title)
        // Only the text can be searched, so an item with no editor leaves Find dimmed.
        .onAppear { findTarget?.show(model.find) }
        .onDisappear {
            findTarget?.remove(model.find)
            model.find.close(returningKeyboard: false)
        }
        .onChange(of: pageHeading, initial: true) { _, heading in model.controller.apply(heading) }
        .onChange(of: heading.titleCaret, initial: true) { _, caret in
            if let caret { model.controller.takeKeyboardInTitle(at: caret) }
        }
    }

    /// The heading as the page will draw it, in the same place, until the page has loaded and drawn its own, so an
    /// item's title shows as soon as the item opens.
    private var headingStandIn: some View {
        PageColumn(column) {
            ItemHeading(
                Text(verbatim: model.session.title), line: heading.line.map { Text(verbatim: $0) }
            ) {
                if let link = heading.link { HeadingLink(link.url, shown: link.shown) }
            }
        }
        .padding(.top, headingTop)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The find bar, over the top of the page, which tells the page how much of it the bar covers.
    private var findBar: some View {
        let find = model.find
        return FindBar(
            query: Bindable(find).query, count: find.count, focusRequest: find.focusRequests, next: find.findNext,
            previous: find.findPrevious, close: { find.close() }
        )
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
            // The bar sits a gap below the page's top, and a match find selects stays a gap below the bar.
            model.controller.setTopInset(Double(height + Spacing.step8 * 2))
        }
    }

    /// The find bar, then the link note and the session's notices, newest last, floating at the top of the page under
    /// the item's bar.
    ///
    /// They float over the heading in the column's width, so they never move the title or the text, and come and go
    /// on the window's motion.
    ///
    /// A notice that only shows acknowledges nothing: only its Dismiss does, through the session.
    private var notices: some View {
        let notices = model.session.notices
        return PageColumn(column) {
            VStack(spacing: Spacing.step8) {
                if model.find.isShown { findBar.transition(.motion(from: .top)) }
                if let note = model.linkNote {
                    FloatingNotice(Text(note), edge: .top) { model.linkNote = nil }
                }
                ForEach(notices) { notice in
                    FloatingNotice(Text(notice.message), actions: actions(for: notice), edge: .top) {
                        model.session.dismiss(notice)
                    }
                }
            }
        }
        .padding(.top, Spacing.step8)
        .motion(
            value: NoticesShown(linkNote: model.linkNote, notices: notices.map(\.id), findIsShown: model.find.isShown))
    }

    /// What the person can do about a notice, in the order the notice offers it.
    private func actions(for notice: EditorSession.Notice) -> [FloatingNotice.Action] {
        var actions: [FloatingNotice.Action] = []
        if model.session.offersTryAgain(notice) {
            actions.append(.init(Text("Try Again", bundle: .module)) { Task { await model.session.tryAgain() } })
        }
        if let text = model.session.unsentText(of: notice) {
            actions.append(
                .init(Text("Copy Text", bundle: .module)) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                })
        }
        if let file = notice.file {
            actions.append(
                .init(Text("Show in Finder", bundle: .module)) {
                    NSWorkspace.shared.activateFileViewerSelecting([file])
                })
        }
        if case .keptAsCopy(let copy) = notice.kind {
            actions.append(
                .init(Text("Open the Copy", bundle: .module)) { model.open(LinkedItem(id: copy, title: "")) })
            if model.session.holdsTextOfACopy {
                actions.append(
                    .init(Text("Show the Item’s Text", bundle: .module)) {
                        Task { await model.session.showItemText() }
                    })
            }
        }
        return actions
    }

    /// Draws the links again when the app comes forward, since what they name may have changed meanwhile.
    private func watchForeground() async {
        for await _ in NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification) {
            model.controller.refreshLinks()
        }
    }
}

/// Which notices show, so a notice comes and goes on the window's motion.
private struct NoticesShown: Equatable {
    // periphery:ignore - Equality compares each field, which tells the window a notice came or went.
    let linkNote: String?
    // periphery:ignore - Equality compares it, as it does the note.
    let notices: [UUID]
    // periphery:ignore - Equality compares it, as it does the note.
    let findIsShown: Bool
}
