import BrowserCore
import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI

/// The webhooks that send the Marfa's events out, and the deliveries of the one the owner chose.
///
/// The app changes, pauses, re-keys and re-sends only the webhooks it registered itself, and deletes any. Another app's
/// or a key's webhook shows what it is, and the controls it cannot use say why they are off.
struct WebhooksPage: View {
    let surface: OwnerSurface
    @State private var isMaking = false
    @State private var isEditing = false
    @State private var shownSecret: ShownWebhookSecret?
    @State private var deleting: Webhook?
    @State private var replacing: Webhook?
    /// The webhook whose sending is being switched, and the value sent.
    @State private var switching: [String: Bool] = [:]
    /// Why the last act on a webhook was not done, under its row.
    @State private var refused: [String: String] = [:]

    var body: some View {
        let webhooks = surface.models.webhooks
        OwnerPageView(
            surface: surface, page: .webhooks, width: .yourMarfaWide,
            hasContent: webhooks.load == .loaded || !webhooks.webhooks.isEmpty,
            load: webhooks.load, reload: { await webhooks.reload() }
        ) {
            head
        } content: {
            if webhooks.webhooks.isEmpty {
                EmptyState(
                    Text(Words.webhooksEmpty.string), detail: Text(Words.webhooksEmptyDetail.string),
                    actionTitle: Text(Words.webhooksNew.string), onAction: { isMaking = true }
                )
                .ownerWriteControl(needs: .webhooksManage)
            } else {
                SurfaceSection {
                    ForEach(webhooks.webhooks) { webhook in
                        row(webhook, in: webhooks)
                    }
                }
            }
            if let id = webhooks.deliveriesWebhook, let webhook = webhooks.webhooks.first(where: { $0.id == id }) {
                WebhookDeliveries(webhooks: webhooks, webhook: webhook)
            }
        }
        .sheet(isPresented: $isMaking) {
            WebhookSheet(surface: surface, mode: .new, isPresented: $isMaking)
        }
        .sheet(isPresented: $isEditing) {
            WebhookSheet(surface: surface, mode: .edit, isPresented: $isEditing)
        }
        .sheet(item: $shownSecret) { secret in
            WebhookSecretSheet(secret: secret) { shownSecret = nil }
        }
        .alert(
            deleting.map { Words.webhookDeleteTitle(Self.host(of: $0)) } ?? "",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { webhook in
            Button(Words.webhooksCancel.string, role: .cancel) {}
            Button(Words.webhooksDeleteConfirm.string, role: .destructive) {
                act(on: webhook) { await webhooks.remove(webhook) }
            }
        } message: { _ in
            Text(Words.webhooksDeleteMessage.string)
        }
        .alert(
            Words.webhooksReplaceTitle.string,
            isPresented: Binding(get: { replacing != nil }, set: { if !$0 { replacing = nil } }),
            presenting: replacing
        ) { webhook in
            Button(Words.webhooksCancel.string, role: .cancel) {}
            Button(Words.webhooksReplaceConfirm.string, role: .destructive) {
                act(on: webhook) {
                    if let secret = await webhooks.replaceSecret(of: webhook) { shownSecret = secret }
                }
            }
        } message: { _ in
            Text(Words.webhooksReplaceMessage.string)
        }
    }

    private var head: some View {
        let webhooks = surface.models.webhooks
        return MarfaHead(
            Text(Words.sectionWebhooks.string),
            count: webhooks.load == .loaded ? Text(verbatim: "\(webhooks.webhooks.count)") : nil
        ) {
            CommandButton(.standard) {
                isMaking = true
            } label: {
                Label {
                    Text(Words.webhooksNew.string)
                } icon: {
                    SymbolIcon(.plus, size: IconSize.button)
                }
            }
            .ownerWriteControl(needs: .webhooksManage)
        }
    }

    // MARK: A webhook

    private func row(_ webhook: Webhook, in webhooks: WebhooksModel) -> some View {
        SurfaceRow(Text(verbatim: webhook.url.absoluteString)) {
            RowTile(.bolt)
        } detail: {
            RowDetail(Text(verbatim: webhook.events.map(\.rawValue).joined(separator: ", ")))
            if let about = Self.about(webhook) {
                RowDetail(Text(verbatim: about))
            }
            if let refused = refused[webhook.id] {
                RowDetail(Text(verbatim: refused), tone: .needsYou)
            }
        } trailing: {
            HStack(spacing: Spacing.step12) {
                let isActive = switching[webhook.id] ?? webhook.isActive
                RowStatus(Text(isActive ? Words.webhooksSending.string : Words.webhooksPaused.string))
                Toggle(
                    isOn: Binding(get: { isActive }, set: { value in setActive(webhook, to: value) })
                ) { EmptyView() }
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .accessibilityLabel(Text(Words.webhooksActive.string))
                .disabled(switching[webhook.id] != nil || !webhooks.isOwn(webhook))
                .help(Self.notOwnTip(webhook, in: webhooks))
                .ownerWriteControl(needs: .webhooksManage)
                menu(webhook, in: webhooks)
            }
        }
    }

    private func menu(_ webhook: Webhook, in webhooks: WebhooksModel) -> some View {
        let own = webhooks.isOwn(webhook)
        return IconMenu {
            Group {
                Button(Words.webhooksEdit.string) {
                    webhooks.beginEditing(webhook)
                    isEditing = true
                }
                Button(webhook.isActive ? Words.webhooksPause.string : Words.webhooksResume.string) {
                    setActive(webhook, to: !webhook.isActive)
                }
                Button(Words.webhooksReplaceSecret.string) { replacing = webhook }
            }
            .disabled(!own)
            .help(Self.notOwnTip(webhook, in: webhooks))
            .ownerWriteControl(needs: .webhooksManage)
            Button(Words.webhooksShowDeliveries.string) {
                Task { await webhooks.showDeliveries(of: webhook) }
            }
            Divider()
            Button(Words.webhooksDelete.string, role: .destructive) { deleting = webhook }
                .ownerWriteControl(needing: webhooks.removeNeeds(webhook))
        }
    }

    /// Turns sending on or off: the switch shows the value sent until the Marfa answers, then what it holds.
    private func setActive(_ webhook: Webhook, to isActive: Bool) {
        switching[webhook.id] = isActive
        act(on: webhook) { await surface.models.webhooks.setActive(webhook, to: isActive) }
    }

    /// Runs one act on a webhook, and says under its row why it was not done.
    private func act(on webhook: Webhook, _ work: @escaping @MainActor () async -> Void) {
        refused[webhook.id] = nil
        Task {
            await work()
            switching[webhook.id] = nil
            refused[webhook.id] = surface.models.webhooks.problem?.message
        }
    }

    /// The line under a webhook's events: the type it is for, and who registered it.
    static func about(_ webhook: Webhook) -> String? {
        let parts = [
            webhook.typeFilter.map { Words.webhookTypeOnly($0) },
            webhook.maker?.name.map { Words.webhookRegisteredBy($0) },
        ].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    static func host(of webhook: Webhook) -> String {
        webhook.url.host() ?? webhook.url.absoluteString
    }
}

extension ShownWebhookSecret: Identifiable {
    var id: String { webhookID }
}

/// The deliveries of one webhook, newest first, with Redeliver on a failed one of the app's own webhooks.
private struct WebhookDeliveries: View {
    let webhooks: WebhooksModel
    let webhook: Webhook
    // periphery:ignore - read and written through `$selection` by `OwnerTable`
    @State private var selection: String?
    /// Why the last Redeliver was not done.
    @State private var refused: String?

    var body: some View {
        SurfaceSection(
            Text(verbatim: Words.deliveriesTitle(WebhooksPage.host(of: webhook))),
            caption: Text(Words.deliveriesCaption.string),
            action: Text(Words.deliveriesHide.string), onAction: { webhooks.hideDeliveries() },
            grouped: false,
            content: {
                if webhooks.deliveries.isEmpty {
                    SurfaceGroup {
                        SurfaceRow(Text(Words.deliveriesEmpty.string))
                    }
                } else {
                    OwnerTable(
                        nameTitle: Text(Words.deliveriesWhen.string),
                        columns: [
                            OwnerColumn(Text(Words.deliveriesEvent.string), width: 170, priority: 3),
                            OwnerColumn(Text(Words.deliveriesOutcome.string), width: 140, priority: 4),
                            OwnerColumn(
                                Text(Words.deliveriesAnswer.string), width: 70, priority: 1, kind: .numeric,
                                alignsTrailing: true),
                            OwnerColumn(
                                Text(Words.deliveriesTries.string), width: 60, priority: 2, kind: .numeric,
                                alignsTrailing: true),
                        ],
                        rows: webhooks.deliveries, selection: $selection, actionsWidth: PartSize.tableActions,
                        title: { Text(verbatim: Words.moment($0.createdAt)) },
                        cell: { delivery, index in
                            switch index {
                            case 0: Text(verbatim: delivery.event.rawValue)
                            case 1: outcome(delivery)
                            case 2: Text(verbatim: delivery.statusCode.map { "\($0)" } ?? "")
                            default: Text(verbatim: "\(delivery.attempt)")
                            }
                        },
                        actions: { delivery in
                            if delivery.status == .failed, webhooks.isOwn(webhook) {
                                CommandButton(.standard, isSmall: true) {
                                    refused = nil
                                    Task {
                                        await webhooks.redeliver(delivery, of: webhook)
                                        refused = webhooks.problem?.message
                                    }
                                } label: {
                                    Text(Words.deliveriesRedeliver.string)
                                }
                                .ownerWriteControl(needs: .webhooksManage)
                            }
                        })
                    if let refused {
                        RowDetail(Text(verbatim: refused), tone: .needsYou)
                            .padding(.horizontal, Spacing.textEdge)
                    }
                    if webhooks.deliveriesNext != nil {
                        CommandButton(.plain) {
                            Task { await webhooks.loadMoreDeliveries(of: webhook) }
                        } label: {
                            Text(Words.deliveriesShowMore.string)
                        }
                    }
                }
            })
    }

    private func outcome(_ delivery: WebhookDelivery) -> RowStatus {
        let outcome = DeliveryOutcome(delivery)
        let tone: RowStatusTone =
            switch outcome.mark {
            case nil: .quiet
            case .needsYou: .needsYou
            case .working: .working
            }
        return RowStatus(Text(verbatim: outcome.words), tone: tone)
    }
}

extension WebhooksPage {

    /// Why a webhook another app or key made cannot be changed here, and whether it can still be deleted; nothing for
    /// the app's own.
    static func notOwnTip(_ webhook: Webhook, in webhooks: WebhooksModel) -> Text {
        guard !webhooks.isOwn(webhook) else { return Text(verbatim: "") }
        let words = webhooks.canRemove(webhook) ? Words.webhooksNotOwnCanDelete : Words.webhooksNotOwn
        return Text(words.string)
    }
}
