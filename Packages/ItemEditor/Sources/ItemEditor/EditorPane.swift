import BrowserCore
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
                    navigation: navigation, rescue: rescue, reports: reports)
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
        // One question for the dialog's message and its Close, so Close acknowledges only what the message named.
        let question = session.closeQuestion
        // SwiftUI asks this at the start of a quit, before the app's delegate, and a Close there would quit with no
        // flush. The app's Quit command sets `quitting` first, so the quit's alert asks instead.
        let asksOnClose = question != nil && !unsavedText.quitting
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
            Button(String(localized: "Close", bundle: .module), role: .destructive) {
                if let question { session.closeConfirmed(question) }
            }
            Button(String(localized: "Cancel", bundle: .module), role: .cancel) {}
        } message: {
            Text(verbatim: question?.message ?? "")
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
        .overlay(alignment: .bottom) {
            if preferences.showsFormattingBar {
                FormattingBar(controller: model.controller, preferences: preferences)
                    .disabled(model.leaving)
            } else {
                HStack {
                    Spacer()
                    Button {
                        preferences.showsFormattingBar = true
                    } label: {
                        Label(String(localized: "Show Formatting Bar", bundle: .module), systemImage: "textformat")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                    .help(String(localized: "Show Formatting Bar", bundle: .module))
                }
                .padding(12)
            }
        }
    }

    @ViewBuilder private var notices: some View {
        if let note = model.linkNote {
            row(Text(note)) {
                Button(String(localized: "Dismiss", bundle: .module)) { model.linkNote = nil }
            }
        }
        ForEach(model.session.notices) { notice in
            row(Text(notice.message)) {
                if notice.canTryAgain {
                    Button(String(localized: "Try Again", bundle: .module)) { Task { await model.session.tryAgain() } }
                }
                if let text = model.session.unsentText(of: notice) {
                    Button(String(localized: "Copy Text", bundle: .module)) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                    }
                }
                if let file = notice.file {
                    Button(String(localized: "Show in Finder", bundle: .module)) {
                        NSWorkspace.shared.activateFileViewerSelecting([file])
                    }
                }
                if case .keptAsCopy(let copy) = notice.kind {
                    Button(String(localized: "Open the Copy", bundle: .module)) {
                        model.open(LinkedItem(id: copy, title: ""))
                    }
                    if model.session.holdsTextOfACopy {
                        Button(String(localized: "Show the Item’s Text", bundle: .module)) {
                            Task { await model.session.showItemText() }
                        }
                    }
                }
                Button(String(localized: "Dismiss", bundle: .module)) { model.session.dismiss(notice) }
            }
        }
    }

    private func row<Buttons: View>(_ message: Text, @ViewBuilder buttons: () -> Buttons) -> some View {
        HStack(alignment: .firstTextBaseline) {
            message.font(.callout).frame(maxWidth: .infinity, alignment: .leading)
            buttons()
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(.quaternary)
    }

    /// Draws the links again when the app comes forward, since what they name may have changed meanwhile.
    private func watchForeground() async {
        for await _ in NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification) {
            model.controller.refreshLinks()
        }
    }
}
