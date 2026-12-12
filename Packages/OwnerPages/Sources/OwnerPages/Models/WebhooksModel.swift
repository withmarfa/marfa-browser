import Foundation
import Marfa
import MarfaAPI
import Observation

/// A webhook's signing secret, shown to the owner once.
///
/// The model hands it to the caller and keeps no copy, and the Marfa does not show it again.
struct ShownWebhookSecret: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let webhookID: String
    let value: String

    var description: String { "ShownWebhookSecret(webhookID: \(webhookID))" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: ["webhookID": webhookID]) }
}

/// What the webhook sheet does after Create or Save.
enum WebhookSheetStep {
    /// The sheet keeps the form, with why it was not sent, or nothing to say where the form shows it.
    case stay(String?)
    /// The sheet becomes the new webhook's secret, which closes only by Done.
    case showSecret(ShownWebhookSecret)
    case close
}

/// What the owner typed for a webhook and has not saved: a new one, or a change to one the app made.
struct WebhookDraft: Hashable, Sendable {
    var url = ""
    var events: Set<WebhookEvent> = []
    var typeFilter = ""
    var isActive = true

    init() {}

    init(_ webhook: Webhook) {
        url = webhook.url.absoluteString
        events = Set(webhook.events)
        typeFilter = webhook.typeFilter ?? ""
        isActive = webhook.isActive
    }

    /// Whether the owner typed anything for a new webhook.
    var isEmpty: Bool { self == WebhookDraft() }

    /// Takes `current` for each part the owner left as `base`, and keeps each part they changed.
    func rebased(from base: WebhookDraft, onto current: WebhookDraft) -> WebhookDraft {
        var rebased = self
        if url == base.url { rebased.url = current.url }
        if events == base.events { rebased.events = current.events }
        if typeFilter == base.typeFilter { rebased.typeFilter = current.typeFilter }
        if isActive == base.isActive { rebased.isActive = current.isActive }
        return rebased
    }
}

/// The webhooks that send Marfa's events out.
///
/// The app changes and re-sends only the ones it made itself, and deletes any. A change sends the version the owner's draft was read at,
/// never one read later, so a change another app made meanwhile is refused and never reverted. A secret the Marfa answers
/// is handed to the caller to show and is never kept here.
@MainActor @Observable
final class WebhooksModel: OwnerDraftHolding {
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var webhooks: [Webhook] = []
    private(set) var problem: OwnerFailure?
    /// The webhook as the Marfa holds it now, after a change was refused because it changed meanwhile.
    private(set) var conflict: Webhook?
    private(set) var deliveries: [WebhookDelivery] = []
    private(set) var deliveriesNext: String?
    /// The webhook the deliveries and their cursor belong to.
    private(set) var deliveriesWebhook: String?
    private var deliveriesGeneration = 0
    private var loadingMoreDeliveries = false

    /// The webhook being changed, and what the owner typed for it.
    ///
    /// A refused save keeps both.
    private(set) var editing: String?
    var draft = WebhookDraft()
    /// A new webhook the owner is making.
    var newDraft = WebhookDraft()
    /// The webhook as it was when the draft started, and its version then.
    private var base = WebhookDraft()
    private var baseVersion: Int?

    private let context: OwnerContext
    private var slot = DraftSlot()

    init(context: OwnerContext) {
        self.context = context
    }

    /// The events a webhook can send, in the order the sheet lists them.
    static let events: [WebhookEvent] = [
        .itemCreated, .itemUpdated, .itemStateChanged, .itemTrashed, .itemRestored, .itemPurged, .metadataChanged,
        .rowsChanged, .edgeCreated, .edgeUpdated, .edgeDeleted, .attentionRaised,
    ]

    var allowance: OwnerAllowance { context.allowance(of: .webhooksManage) }
    var canManage: Bool { allowance.isAllowed }

    /// Whether this app made the webhook, by the app's sign-in: another app's webhook stays read-only, even under the same
    /// name.
    func isOwn(_ webhook: Webhook) -> Bool {
        guard let clientID = context.clientID, let maker = webhook.maker else { return false }
        return maker.kind == .app && maker.id == clientID
    }

    /// Whether the owner may change this webhook, replace its secret or re-send its deliveries from here: only one the
    /// app made, since the Marfa refuses those for another maker's.
    func canChange(_ webhook: Webhook) -> Bool { canManage && isOwn(webhook) }

    /// The permissions deleting this webhook needs: another maker's also needs `keys.manage`.
    func removeNeeds(_ webhook: Webhook) -> [InstancePermission] {
        isOwn(webhook) ? [.webhooksManage] : [.webhooksManage, .keysManage]
    }

    /// Whether the owner may delete this webhook from here, whichever app or key made it.
    func canRemove(_ webhook: Webhook) -> Bool {
        removeNeeds(webhook).allSatisfy { context.allowance(of: $0).isAllowed }
    }

    /// Reads the webhooks again.
    ///
    /// A draft the owner has not changed starts again from what the Marfa holds now. One they changed keeps the version it
    /// was read at.
    func reload() async {
        guard canManage else { return }
        if webhooks.isEmpty, load != .loaded { load = .loading }
        switch await context.call({ server throws(MarfaError) in try await server.webhooks() }) {
        case .success(let read):
            webhooks = read
            if let editing, !hasEditChanges, let current = read.first(where: { $0.id == editing }) {
                start(from: current)
            }
            load = .loaded
        case .failure(let failure):
            load = .failed(failure)
        }
    }

    // MARK: Making one

    /// Makes a webhook from ``newDraft``, and answers its secret for the caller to show once.
    ///
    /// The secret is not kept here. A refusal keeps the draft and answers `nil`.
    @discardableResult
    func make() async -> ShownWebhookSecret? {
        guard canManage else { return nil }
        problem = nil
        let sent = newDraft
        let parts: (URL, [WebhookEvent])
        switch Self.parts(of: sent) {
        case .success(let read): parts = read
        case .failure(let failure):
            problem = failure
            return nil
        }
        let (url, events) = parts
        let filter = sent.typeFilter.isEmpty ? nil : sent.typeFilter
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.createWebhook(url: url, events: events, typeFilter: filter, expecting: instance)
        }) {
        case .success(let created):
            webhooks.append(created.webhook)
            // What the owner typed while the webhook was being made stays for the next one.
            newDraft = newDraft.rebased(from: sent, onto: WebhookDraft())
            return ShownWebhookSecret(webhookID: created.webhook.id, value: created.secret)
        case .failure(let failure):
            problem = failure
            await context.askForMore(failure)
            return nil
        }
    }

    /// Sends what the webhook sheet holds, and answers what the sheet does next.
    func send(_ mode: WebhookSheet.Mode) async -> WebhookSheetStep {
        switch mode {
        case .new:
            guard let secret = await make() else { return .stay(problem?.message) }
            return .showSecret(secret)
        case .edit:
            guard await saveEdit() != nil else { return .close }
            // A conflict has its own row with the choices.
            return .stay(conflict == nil ? problem?.message : nil)
        }
    }

    /// The address and events of a draft, or why they cannot be sent.
    private static func parts(of draft: WebhookDraft) -> Result<(URL, [WebhookEvent]), OwnerFailure> {
        guard let url = URL(string: draft.url.trimmingCharacters(in: .whitespaces)), url.scheme != nil,
            url.host() != nil
        else {
            return .failure(
                .rejected(Words.webhookEnterAddress.string))
        }
        guard !draft.events.isEmpty else {
            return .failure(.rejected(Words.webhookChooseEvent.string))
        }
        return .success((url, draft.events.sorted { $0.rawValue < $1.rawValue }))
    }

    // MARK: Changing one

    func beginEditing(_ webhook: Webhook) {
        guard canChange(webhook) else { return }
        editing = webhook.id
        start(from: webhook)
        conflict = nil
        problem = nil
    }

    private func start(from webhook: Webhook) {
        draft = WebhookDraft(webhook)
        base = draft
        baseVersion = webhook.version
    }

    func cancelEditing() {
        editing = nil
        conflict = nil
        problem = nil
    }

    private var hasEditChanges: Bool { editing != nil && draft != base }

    /// Whether the owner typed a change to a webhook, or anything for a new one, that is not saved.
    var hasUnsavedDraft: Bool { hasEditChanges || !newDraft.isEmpty }

    func registerDrafts() { slot.register("Webhook", holder: self, in: context) }

    @discardableResult func unregisterDrafts() -> Task<Void, Never>? { slot.unregister(from: context) }

    /// Saves a changed webhook, before the app quits, closes a window or signs out.
    ///
    /// A new webhook is never made here, since its secret would show to no one: it answers that it is not made, so the
    /// owner makes it or lets it go.
    func saveDraft() async -> OwnerFailure? {
        if hasEditChanges, let failure = await save(asking: false) { return failure }
        guard newDraft.isEmpty else {
            return .rejected(
                Words.draftWebhookNotMade.string)
        }
        return nil
    }

    /// Sends the change with the version the draft was read at.
    ///
    /// If another app or window changed the webhook since, the Marfa refuses: the draft stays as typed, and ``conflict``
    /// holds what the Marfa now holds. It answers why it was not saved, or `nil`.
    @discardableResult
    func saveEdit() async -> OwnerFailure? { await save(asking: true) }

    private func save(asking: Bool) async -> OwnerFailure? {
        guard let id = editing else { return nil }
        guard let webhook = webhooks.first(where: { $0.id == id }) else { return fail(.notFound) }
        guard canChange(webhook) else { return fail(.notPermitted(InstancePermission.webhooksManage.rawValue)) }
        let url: URL
        let events: [WebhookEvent]
        switch Self.parts(of: draft) {
        case .success(let parts): (url, events) = parts
        case .failure(let failure): return fail(failure)
        }
        problem = nil
        conflict = nil
        let draft = draft
        let instance = context.instanceID
        let version = baseVersion ?? webhook.version
        let filter: Replacement<String> = draft.typeFilter.isEmpty ? .clear : .set(draft.typeFilter)
        switch await context.call({ server throws(MarfaError) in
            try await server.updateWebhook(
                id: id, version: version, url: url, events: events, typeFilter: filter, isActive: draft.isActive,
                expecting: instance)
        }) {
        case .success(let saved):
            replace(saved)
            editing = nil
            return nil
        case .failure(let failure):
            if failure.isConflict { await readCurrent(id) }
            if asking { await context.askForMore(failure) }
            return fail(failure)
        }
    }

    private func fail(_ failure: OwnerFailure) -> OwnerFailure {
        problem = failure
        return failure
    }

    /// Turns sending on or off, with the version the page shows.
    func setActive(_ webhook: Webhook, to isActive: Bool) async {
        guard canChange(webhook) else { return }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.updateWebhook(
                id: webhook.id, version: webhook.version, isActive: isActive, expecting: instance)
        }) {
        case .success(let saved):
            replace(saved)
            moveBase(to: saved, sent: webhook.version)
        case .failure(let failure):
            problem = failure
            if failure.isConflict { await readCurrent(webhook.id) }
            await context.askForMore(failure)
        }
    }

    /// Takes the webhook the Marfa answered a change of the app's own as the edit's base, so the owner's next save sends
    /// its version and keeps what they typed.
    ///
    /// Only when the change was sent at the edit's base version: otherwise another writer's change sits between them,
    /// and the next save must conflict rather than overwrite it.
    private func moveBase(to saved: Webhook, sent: Int) {
        guard editing == saved.id, baseVersion == sent else { return }
        let current = WebhookDraft(saved)
        draft = draft.rebased(from: base, onto: current)
        base = current
        baseVersion = saved.version
    }

    /// The owner chose to use what the Marfa holds now: their draft gives way to it.
    func useCurrent() {
        guard let conflict else { return }
        replace(conflict)
        if editing == conflict.id { start(from: conflict) }
        self.conflict = nil
        problem = nil
    }

    /// The owner chose to keep their changes over what the Marfa holds now, after a conflict.
    ///
    /// Each part they did not change takes the current value, and the next save sends the current version, so it goes
    /// through unless the webhook changes again.
    func keepMine() {
        guard let conflict, editing == conflict.id else { return }
        replace(conflict)
        let current = WebhookDraft(conflict)
        draft = draft.rebased(from: base, onto: current)
        base = current
        baseVersion = conflict.version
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

    func remove(_ webhook: Webhook) async {
        guard canRemove(webhook) else { return }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.deleteWebhook(id: webhook.id, expecting: instance)
        }) {
        case .success:
            webhooks.removeAll { $0.id == webhook.id }
            if editing == webhook.id { cancelEditing() }
        case .failure(let failure):
            if failure.isGone { webhooks.removeAll { $0.id == webhook.id } }
            problem = failure
            await context.askForMore(failure)
        }
    }

    /// Makes a new secret, sent with the version the page shows, and answers it for the caller to show once.
    ///
    /// The secret is not kept here.
    @discardableResult
    func replaceSecret(of webhook: Webhook) async -> ShownWebhookSecret? {
        guard canChange(webhook) else { return nil }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.replaceWebhookSecret(id: webhook.id, version: webhook.version, expecting: instance)
        }) {
        case .success(let created):
            replace(created.webhook)
            moveBase(to: created.webhook, sent: webhook.version)
            return ShownWebhookSecret(webhookID: created.webhook.id, value: created.secret)
        case .failure(let failure):
            problem = failure
            if failure.isConflict { await readCurrent(webhook.id) }
            await context.askForMore(failure)
            return nil
        }
    }

    // MARK: Deliveries

    func showDeliveries(of webhook: Webhook) async {
        guard canManage else { return }
        problem = nil
        deliveriesGeneration += 1
        let mine = deliveriesGeneration
        loadingMoreDeliveries = false
        if deliveriesWebhook != webhook.id {
            deliveriesWebhook = webhook.id
            deliveries = []
            deliveriesNext = nil
        }
        switch await context.call({ server throws(MarfaError) in
            try await server.webhookDeliveries(id: webhook.id, limit: 25)
        }) {
        case .success(let page):
            guard mine == deliveriesGeneration else { return }
            deliveries = page.deliveries
            deliveriesNext = page.next
        case .failure(let failure): problem = failure
        }
    }

    /// Sends a failed delivery of one of the app's own webhooks again, and shows the delivery as the Marfa now holds it.
    func redeliver(_ delivery: WebhookDelivery, of webhook: Webhook) async {
        guard canChange(webhook) else { return }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.redeliver(delivery: delivery.id, ofWebhook: webhook.id, expecting: instance)
        }) {
        case .success(let sent):
            if let index = deliveries.firstIndex(where: { $0.id == delivery.id }) { deliveries[index] = sent }
        case .failure(let failure):
            problem = failure
            await context.askForMore(failure)
        }
    }

    /// Stops showing a webhook's deliveries.
    func hideDeliveries() {
        deliveriesGeneration += 1
        deliveriesWebhook = nil
        deliveries = []
        deliveriesNext = nil
        loadingMoreDeliveries = false
    }

    func loadMoreDeliveries(of webhook: Webhook) async {
        guard canManage, !loadingMoreDeliveries, deliveriesWebhook == webhook.id, let cursor = deliveriesNext else {
            return
        }
        loadingMoreDeliveries = true
        let mine = deliveriesGeneration
        defer { if mine == deliveriesGeneration { loadingMoreDeliveries = false } }
        switch await context.call({ server throws(MarfaError) in
            try await server.webhookDeliveries(id: webhook.id, after: cursor, limit: 25)
        }) {
        case .success(let page):
            guard mine == deliveriesGeneration else { return }
            deliveries += page.deliveries
            deliveriesNext = page.next
        case .failure(let failure):
            if mine == deliveriesGeneration { problem = failure }
        }
    }
}
