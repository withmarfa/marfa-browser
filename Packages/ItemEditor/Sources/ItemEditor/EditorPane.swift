import BrowserCore
import BrowserDesign
import SwiftUI

/// The editor for one item: its title above its text, with the formatting bar below.
struct EditorPane: View {
    let itemID: String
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
                EditorContent(model: model, preferences: preferences, unsavedText: unsavedText)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task(id: itemID) {
            await slot.show {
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
    let preferences: AppPreferences
    let unsavedText: UnsavedText

    var body: some View {
        let session = model.session
        // SwiftUI asks this at the start of a quit, before the app's delegate, and a Close there would quit with no
        // flush. The app's Quit command sets `quitting` first, so the quit's alert asks instead.
        let asksOnClose = session.hasTextNotKept && !unsavedText.quitting
        VStack(spacing: 0) {
            notices
            switch session.phase {
            case .opening:
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .notHereYet:
                ContentUnavailableView(
                    String(localized: "Not on This Mac Yet", bundle: .module), systemImage: "arrow.down.circle",
                    description: Text(
                        "This item hasn’t reached this Mac yet. It shows here once your Marfa has finished filling it.",
                        bundle: .module))
            case .unavailable(let reason):
                ContentUnavailableView(
                    String(localized: "Can’t Open This Item", bundle: .module), systemImage: "exclamationmark.triangle",
                    description: Text(reason))
            case .gone where !session.canEdit:
                ContentUnavailableView(
                    String(localized: "Item Not Found", bundle: .module), systemImage: "questionmark.folder",
                    description: Text(
                        "This item was deleted, or it isn’t on this Mac.", bundle: .module))
            case .ready, .gone:
                editor
            }
        }
        .motion(value: NoticesShown(linkNote: model.linkNote, notices: session.notices.map(\.id)))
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

    private var editor: some View {
        VStack(spacing: 0) {
            TextField(
                String(localized: "Title", bundle: .module), text: Bindable(model.session).title, axis: .vertical
            )
            .textFieldStyle(.plain)
            .font(.largeTitle.bold())
            .lineLimit(1...4)
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .disabled(model.leaving)
            .onSubmit { model.controller.focus() }
            if model.session.readOnly {
                Text(
                    "A connector keeps this item, so it’s meant to be read only. You can still edit it.",
                    bundle: .module
                )
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24).padding(.top, 4)
            }
            EditorWebView(controller: model.controller)
        }
        .bottomBar {
            FormattingBar(controller: model.controller, preferences: preferences)
                .disabled(model.leaving)
        }
    }

    /// The link note and the session's notices above the editor, newest last.
    ///
    /// They take their place in the layout and push the title and the text down.
    ///
    /// A notice that only shows acknowledges nothing: only its Dismiss does, through the session.
    @ViewBuilder private var notices: some View {
        let notices = model.session.notices
        VStack(spacing: Spacing.step8) {
            if let note = model.linkNote {
                FloatingNotice(Text(note), edge: .top) { model.linkNote = nil }
            }
            ForEach(notices) { notice in
                FloatingNotice(Text(notice.message), actions: actions(for: notice), edge: .top) {
                    model.session.dismiss(notice)
                }
            }
        }
        .padding(.horizontal, Spacing.step16)
        .padding(.top, model.linkNote == nil && notices.isEmpty ? 0 : Spacing.step8)
    }

    /// What the person can do about a notice, in the order the notice offers it.
    private func actions(for notice: EditorSession.Notice) -> [FloatingNotice.Action] {
        var actions: [FloatingNotice.Action] = []
        if notice.canTryAgain {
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

/// Which notices show, so the editor moves its layout on the window's motion when one comes or goes.
private struct NoticesShown: Equatable {
    let linkNote: String?
    let notices: [UUID]
}
