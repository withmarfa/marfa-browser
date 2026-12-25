import AppKit
import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI

/// The sheet that makes a webhook, or changes one the app made.
///
/// What the owner types is the model's draft, which the app saves or reports before it quits, so Cancel closes the sheet
/// and keeps nothing only for a new webhook. Once a new webhook is made, the same sheet shows its secret until Done. The
/// sheet reads its own access: it is presented outside the page's environment.
struct WebhookSheet: View {
    enum Mode { case new, edit }

    let surface: OwnerSurface
    let mode: Mode
    @Binding var isPresented: Bool
    @State private var failure: String?
    @State private var isSending = false
    /// The new webhook's secret, shown in place of the form; the sheet keeps it only while it is open.
    @State private var secret: ShownWebhookSecret?

    var body: some View {
        Group {
            if let secret {
                WebhookSecretSheet(secret: secret) { isPresented = false }
            } else {
                form
            }
        }
        // The secret shows only once, so a quit does not take it away.
        .presentationPreventsAppTermination(secret != nil)
    }

    private var form: some View {
        let webhooks = surface.models.webhooks
        return SheetForm(
            Text(mode == .new ? Words.webhooksNew.string : Words.webhookEditTitle.string),
            message: mode == .new ? Text(Words.webhookNewMessage.string) : nil
        ) {
            if mode == .edit, webhooks.conflict != nil {
                conflict(webhooks)
            }
            BoxedTextField(Text(Words.webhookAddressPrompt.string), text: field(\.url))
                .accessibilityLabel(Text(Words.webhookAddress.string))
                .ownerWriteControl(needs: .webhooksManage)
            Text(Words.webhookEvents.string)
                .textStyle(.subheadline)
                .foregroundStyle(DesignColor.textSecondary)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)])
            {
                ForEach(WebhooksModel.events, id: \.rawValue) { event in
                    Toggle(isOn: chosen(event)) {
                        Text(verbatim: event.rawValue)
                    }
                    .toggleStyle(.checkbox)
                    .ownerWriteControl(needs: .webhooksManage)
                }
            }
            Text(Words.webhookTypeFilter.string)
                .textStyle(.subheadline)
                .foregroundStyle(DesignColor.textSecondary)
            BoxedTextField(Text(Words.webhookTypeFilterPrompt.string), text: field(\.typeFilter))
                .accessibilityLabel(Text(Words.webhookTypeFilter.string))
                .ownerWriteControl(needs: .webhooksManage)
            if let failure {
                Text(verbatim: failure)
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.needsYou)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } foot: {
            // While Create is being sent, the sheet stays: closing it would lose the new webhook's only shown secret.
            CommandButton(.plain, action: cancel) {
                Text(Words.webhooksCancel.string)
            }
            .keyboardShortcut(.cancelAction)
            .disabled(isSending)
            CommandButton(.main, action: send) {
                Text(mode == .new ? Words.webhookCreate.string : Words.webhookSave.string)
            }
            .disabled(isSending || !isComplete)
            .ownerWriteControl(needs: .webhooksManage)
            .keyboardShortcut(.defaultAction)
        }
        .environment(\.ownerAccess, surface.access(.webhooks))
        .environment(\.ownerGrants, surface.grants)
    }

    /// Whether the draft names an address and at least one event, which the Marfa needs.
    private var isComplete: Bool {
        !draft.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !draft.events.isEmpty
    }

    private var draft: WebhookDraft {
        let webhooks = surface.models.webhooks
        return mode == .new ? webhooks.newDraft : webhooks.draft
    }

    private func update(_ change: (inout WebhookDraft) -> Void) {
        let webhooks = surface.models.webhooks
        switch mode {
        case .new: change(&webhooks.newDraft)
        case .edit: change(&webhooks.draft)
        }
    }

    private func field(_ path: WritableKeyPath<WebhookDraft, String>) -> Binding<String> {
        Binding(get: { draft[keyPath: path] }, set: { value in update { $0[keyPath: path] = value } })
    }

    private func chosen(_ event: WebhookEvent) -> Binding<Bool> {
        Binding(
            get: { draft.events.contains(event) },
            set: { isOn in
                update { draft in
                    if isOn { draft.events.insert(event) } else { draft.events.remove(event) }
                }
            })
    }

    /// The row a conflict shows: what the owner typed stays, and they take the current webhook or keep theirs.
    private func conflict(_ webhooks: WebhooksModel) -> some View {
        VStack(alignment: .leading, spacing: Spacing.step8) {
            Text(Words.webhookConflict.string)
                .textStyle(.callout)
                .foregroundStyle(DesignColor.needsYou)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Spacing.step8) {
                CommandButton(.standard, isSmall: true, action: { webhooks.useCurrent() }) {
                    Text(Words.webhookUseCurrent.string)
                }
                CommandButton(.standard, isSmall: true, action: { webhooks.keepMine() }) {
                    Text(Words.webhookKeepMine.string)
                }
            }
            .ownerWriteControl(needs: .webhooksManage)
        }
    }

    private func cancel() {
        let webhooks = surface.models.webhooks
        switch mode {
        case .new: webhooks.newDraft = WebhookDraft()
        case .edit: webhooks.cancelEditing()
        }
        failure = nil
        isPresented = false
    }

    private func send() {
        let webhooks = surface.models.webhooks
        isSending = true
        failure = nil
        Task {
            defer { isSending = false }
            switch await webhooks.send(mode) {
            case .stay(let reason): failure = reason
            case .showSecret(let made): secret = made
            case .close: isPresented = false
            }
        }
    }
}

/// A webhook's secret, shown once.
///
/// It closes only by Done, so it is not lost to a click outside; once closed, the page keeps no copy.
struct WebhookSecretSheet: View {
    let secret: ShownWebhookSecret
    let done: () -> Void
    @State private var copied = false

    var body: some View {
        SheetForm(Text(Words.webhookSecretTitle.string), message: Text(Words.webhookSecretMessage.string)) {
            HStack(spacing: Spacing.step8) {
                Text(verbatim: secret.value)
                    .textStyle(.body)
                    .monospaced()
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                CommandButton(.standard, isSmall: true, action: copy) {
                    Label {
                        Text(copied ? Words.webhookCopied.string : Words.webhookCopy.string)
                    } icon: {
                        if copied { SymbolIcon(.check, size: IconSize.smallButton) }
                    }
                }
            }
        } foot: {
            CommandButton(.main, action: { done() }) {
                Text(Words.webhookDone.string)
            }
            .keyboardShortcut(.defaultAction)
        }
        .interactiveDismissDisabled()
    }

    private func copy() {
        KeyCopy.pasteboard(secret.value)
        copied = true
        Task {
            try? await Task.sleep(for: Motion.doneHold)
            copied = false
        }
    }
}
