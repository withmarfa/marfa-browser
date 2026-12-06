import Foundation
import Marfa
import MarfaAPI
import Observation

/// A webhook's signing secret, shown to the owner once.
///
/// Nothing keeps it, and the Marfa does not show it again.
public struct ShownWebhookSecret: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public let webhookID: String
    public let value: String

    public var description: String { "ShownWebhookSecret(webhookID: \(webhookID))" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: ["webhookID": webhookID]) }
}

/// What the owner typed for a webhook and has not saved: a new one, or a change to one the app made.
public struct WebhookDraft: Hashable, Sendable {
    public var url = ""
    public var events: Set<WebhookEvent> = []
    public var typeFilter = ""
    public var isActive = true

    public init() {}

    public init(_ webhook: Webhook) {
        url = webhook.url.absoluteString
        events = Set(webhook.events)
        typeFilter = webhook.typeFilter ?? ""
        isActive = webhook.isActive
    }
}

/// The webhooks that send Marfa's events out.
///
/// The app changes and re-sends only the ones it made itself.
@MainActor @Observable
public final class WebhooksModel: OwnerDraftHolding {
    public private(set) var load: OwnerLoad = .notLoaded
    public private(set) var webhooks: [Webhook] = []
    public private(set) var problem: OwnerFailure?
    /// A new secret, until the owner has copied it.
    public private(set) var shown: ShownWebhookSecret?
    /// The webhook as the Marfa holds it now, after a change was refused because it changed meanwhile.
    public private(set) var conflict: Webhook?
    public private(set) var deliveries: [WebhookDelivery] = []
    public private(set) var deliveriesNext: String?

    /// The webhook being changed, and what the owner typed for it.
    ///
    /// A refused save keeps both.
    public private(set) var editing: String?
    public var draft = WebhookDraft()
    /// A new webhook the owner is making.
    public var newDraft = WebhookDraft()

    private let context: OwnerContext
    private var registration: Any?

    public init(context: OwnerContext) {
        self.context = context
    }

    public var allowance: OwnerAllowance { context.allowance(of: .webhooksManage) }
    public var canManage: Bool { allowance.isAllowed }

    /// Whether this app made the webhook, by the app's sign-in: another app's webhook stays read-only, even under the same
    /// name.
    public func isOwn(_ webhook: Webhook) -> Bool {
        guard let clientID = context.clientID, let maker = webhook.maker else { return false }
        return maker.kind == .app && maker.id == clientID
    }

    /// Whether the owner may change, remove or re-send this webhook's deliveries from here.
    public func canChange(_ webhook: Webhook) -> Bool { canManage && isOwn(webhook) }

    public func reload() async {
        guard canManage else { return }
        if webhooks.isEmpty { load = .loading }
        switch await context.call({ server throws(MarfaError) in try await server.webhooks() }) {
        case .success(let read):
            webhooks = read
            load = .loaded
        case .failure(let failure):
            load = .failed(failure)
            await context.askForMore(failure)
        }
    }

    // MARK: Making one

    /// Makes a webhook from ``newDraft``.
    ///
    /// Its secret is in ``shown`` until the owner has copied it. A refusal keeps the draft.
    @discardableResult
    public func make() async -> Bool {
        guard canManage, let url = URL(string: newDraft.url.trimmingCharacters(in: .whitespaces)),
            !newDraft.events.isEmpty
        else { return false }
        problem = nil
        let events = newDraft.events.sorted { $0.rawValue < $1.rawValue }
        let filter = newDraft.typeFilter.isEmpty ? nil : newDraft.typeFilter
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.createWebhook(url: url, events: events, typeFilter: filter, expecting: instance)
        }) {
        case .success(let created):
            webhooks.append(created.webhook)
            shown = ShownWebhookSecret(webhookID: created.webhook.id, value: created.secret)
            newDraft = WebhookDraft()
            return true
        case .failure(let failure):
            problem = failure
            return false
        }
    }

    public func finishShowing() { shown = nil }

    // MARK: Changing one

    public func beginEditing(_ webhook: Webhook) {
        guard canChange(webhook) else { return }
        editing = webhook.id
        draft = WebhookDraft(webhook)
        conflict = nil
        problem = nil
    }

    public func cancelEditing() {
        editing = nil
        conflict = nil
    }

    public var hasUnsavedDraft: Bool {
        guard let editing, let webhook = webhooks.first(where: { $0.id == editing }) else { return false }
        return draft != WebhookDraft(webhook)
    }

    public func registerDrafts() {
        registration = context.register("Webhook", holder: self)
    }

    public func saveDraft() async -> OwnerFailure? {
        await saveEdit()
        return problem
    }

    /// Sends the change with the version of the webhook the owner read.
    ///
    /// If another app or window changed it meanwhile, the Marfa refuses: the draft stays as typed, and ``conflict`` holds
    /// what the Marfa now holds.
    public func saveEdit() async {
        guard let id = editing, let webhook = webhooks.first(where: { $0.id == id }), canChange(webhook),
            let url = URL(string: draft.url.trimmingCharacters(in: .whitespaces)), !draft.events.isEmpty
        else { return }
        problem = nil
        conflict = nil
        let draft = draft
        let instance = context.instanceID
        let version = webhook.version
        let events = draft.events.sorted { $0.rawValue < $1.rawValue }
        let filter: Replacement<String> = draft.typeFilter.isEmpty ? .clear : .set(draft.typeFilter)
        switch await context.call({ server throws(MarfaError) in
            try await server.updateWebhook(
                id: id, version: version, url: url, events: events, typeFilter: filter, isActive: draft.isActive,
                expecting: instance)
        }) {
        case .success(let saved):
            replace(saved)
            editing = nil
        case .failure(let failure):
            problem = failure
            if failure.isConflict { await readCurrent(id) }
        }
    }

    /// Turns sending on or off, with the version read.
    public func setActive(_ webhook: Webhook, to isActive: Bool) async {
        guard canChange(webhook) else { return }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.updateWebhook(
                id: webhook.id, version: webhook.version, isActive: isActive, expecting: instance)
        }) {
        case .success(let saved): replace(saved)
        case .failure(let failure):
            problem = failure
            if failure.isConflict { await readCurrent(webhook.id) }
        }
    }

    /// The owner chose to use what the Marfa holds now: their draft gives way to it.
    public func useCurrent() {
        guard let conflict else { return }
        replace(conflict)
        draft = WebhookDraft(conflict)
        self.conflict = nil
        problem = nil
    }

    private func readCurrent(_ id: String) async {
        if case .success(let current) = await context.call({ server throws(MarfaError) in
            try await server.webhook(id: id)
        }) {
            conflict = current
        }
    }

    private func replace(_ webhook: Webhook) {
        if let index = webhooks.firstIndex(where: { $0.id == webhook.id }) { webhooks[index] = webhook }
    }

    public func remove(_ webhook: Webhook) async {
        guard canChange(webhook) else { return }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.deleteWebhook(id: webhook.id, expecting: instance)
        }) {
        case .success: webhooks.removeAll { $0.id == webhook.id }
        case .failure(let failure):
            if failure.isGone { webhooks.removeAll { $0.id == webhook.id } }
            problem = failure
        }
    }

    /// Makes a new secret, sent with the version read.
    ///
    /// It is in ``shown`` until the owner has copied it.
    public func replaceSecret(of webhook: Webhook) async {
        guard canChange(webhook) else { return }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.replaceWebhookSecret(id: webhook.id, version: webhook.version, expecting: instance)
        }) {
        case .success(let created):
            replace(created.webhook)
            shown = ShownWebhookSecret(webhookID: created.webhook.id, value: created.secret)
        case .failure(let failure):
            problem = failure
            if failure.isConflict { await readCurrent(webhook.id) }
        }
    }

    // MARK: Deliveries

    public func showDeliveries(of webhook: Webhook) async {
        guard canManage else { return }
        problem = nil
        switch await context.call({ server throws(MarfaError) in
            try await server.webhookDeliveries(id: webhook.id, limit: 25)
        }) {
        case .success(let page):
            deliveries = page.deliveries
            deliveriesNext = page.next
        case .failure(let failure): problem = failure
        }
    }

    public func loadMoreDeliveries(of webhook: Webhook) async {
        guard canManage, let cursor = deliveriesNext else { return }
        if case .success(let page) = await context.call({ server throws(MarfaError) in
            try await server.webhookDeliveries(id: webhook.id, after: cursor, limit: 25)
        }) {
            deliveries += page.deliveries
            deliveriesNext = page.next
        }
    }

    /// Sends a failed delivery again.
    ///
    /// Only the app's own webhooks can.
    public func redeliver(_ delivery: WebhookDelivery, of webhook: Webhook) async {
        guard canChange(webhook) else { return }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.redeliver(delivery: delivery.id, ofWebhook: webhook.id, expecting: instance)
        }) {
        case .success(let sent):
            if let index = deliveries.firstIndex(where: { $0.id == delivery.id }) { deliveries[index] = sent }
        case .failure(let failure): problem = failure
        }
    }
}
