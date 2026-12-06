import BrowserCore
import Foundation
import Marfa
import Synchronization

/// The saves that were queued and have no answer yet, so a later answer can be told to the editor with the text it
/// belongs to.
final class SettlementLedger: Sendable {
    struct Entry: Sendable {
        var itemID: String
        var edit: DocumentEdit
    }

    private let entries = Mutex<[String: Entry]>([:])

    func record(write: String, item: String, edit: DocumentEdit) {
        entries.withLock { $0[write] = Entry(itemID: item, edit: edit) }
    }

    func waiting(for item: String) -> [String: Entry] {
        entries.withLock { $0.filter { $0.value.itemID == item } }
    }

    func settle(_ write: String) {
        entries.withLock { $0[write] = nil }
    }
}

/// An ``ItemDocument`` over one item of a working copy.
///
/// It reads the item's title and body by its type's `title_field` and `body_field`, byte for byte. A save sends only the
/// fields that changed, based on the version the editor read, and says where the text went; no outcome drops it.
public struct MarfaDocument: ItemDocument, DocumentPresenceReporting {
    public let id: String

    private let copy: WorkingCopy
    private let keeper: any CopyKeeping
    private let ledger: SettlementLedger
    private let patience: Duration

    init(id: String, copy: WorkingCopy, keeper: any CopyKeeping, ledger: SettlementLedger, patience: Duration) {
        self.id = id
        self.copy = copy
        self.keeper = keeper
        self.ledger = ledger
        self.patience = patience
    }

    /// The item as it is now, or `nil` when the copy does not hold it, as after it was deleted.
    ///
    /// Throws ``DataError/notHereYet`` before the copy has the item, and never `hydrationIncomplete`.
    public func read() async throws -> ItemText? {
        guard let item = try await held() else { return nil }
        return Self.text(of: item)
    }

    public func save(_ edit: DocumentEdit, readAt version: Int64) async throws -> SaveOutcome {
        guard !edit.isEmpty else { return .saved(version: version) }
        let item: Item
        do {
            guard let held = try await copy.items.get(id) else {
                return .refused(UnsentEdit(edit: edit, reason: SaveWords.gone))
            }
            item = held
            if held.unreadableProperties != nil {
                return .held(UnsentEdit(edit: edit, reason: SaveWords.notHereYet))
            }
        } catch let error as MarfaError {
            return error.isHydrationNeeded
                ? .held(UnsentEdit(edit: edit, reason: SaveWords.notHereYet))
                : .refused(UnsentEdit(edit: edit, reason: SaveWords.refused(error)))
        }
        let write: QueuedWrite
        do {
            let fields = try await copy.catalog.itemType(item.type)
            write = try await copy.items.updateAsRead(
                id, Self.change(edit, titleField: fields.titleField, bodyField: fields.bodyField, version: version))
        } catch let error as MarfaError {
            return .refused(UnsentEdit(edit: edit, reason: SaveWords.refused(error)))
        }
        await send()
        return await outcome(of: write.id, edit: edit)
    }

    public func updates() -> AsyncStream<ItemText> {
        let (stream, continuation) = AsyncStream<ItemText>.makeStream()
        let copy = copy
        let id = id
        let updates = copy.updates()
        let task = Task {
            var last = try? await copy.items.get(id).map(Self.text(of:))
            for await update in updates {
                guard Self.touches(update, id) else { continue }
                guard let item = try? await copy.items.get(id) else { continue }
                let text = Self.text(of: item)
                if text != last {
                    last = text
                    continuation.yield(text)
                }
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    public func settlements() -> AsyncStream<SaveSettlement> {
        let (stream, continuation) = AsyncStream<SaveSettlement>.makeStream()
        let (copy, id, ledger) = (copy, id, ledger)
        let updates = copy.updates()
        let task = Task {
            for await update in updates {
                guard Self.touchesQueue(update) else { continue }
                for settlement in await Self.answered(copy: copy, item: id, ledger: ledger) {
                    continuation.yield(settlement)
                }
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    public func presence() -> AsyncStream<DocumentPresence> {
        let (stream, continuation) = AsyncStream<DocumentPresence>.makeStream()
        let (copy, id) = (copy, id)
        let updates = copy.updates()
        let task = Task {
            var last = await Self.presence(copy: copy, id: id)
            continuation.yield(last)
            for await update in updates {
                guard Self.touches(update, id) || update.connection != .connecting else { continue }
                let now = await Self.presence(copy: copy, id: id)
                if now != last {
                    last = now
                    continuation.yield(now)
                }
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    // MARK: Reading

    private func held() async throws -> Item? {
        let item: Item?
        do {
            item = try await copy.items.get(id)
        } catch let error as MarfaError where error.isHydrationNeeded {
            throw DataError.notHereYet
        }
        if let item, item.unreadableProperties != nil { throw DataError.notHereYet }
        return item
    }

    static func text(of item: Item) -> ItemText {
        ItemText(id: item.id, title: item.title, body: item.body, version: item.version, readOnly: item.readOnly)
    }

    static func presence(copy: WorkingCopy, id: String) async -> DocumentPresence {
        do {
            guard let item = try await copy.items.get(id) else { return .gone }
            return item.unreadableProperties == nil ? .here : .notHereYet
        } catch let error as MarfaError where error.isHydrationNeeded {
            return .notHereYet
        } catch {
            return .notHereYet
        }
    }

    private static func touches(_ update: CopyUpdate, _ id: String) -> Bool {
        switch update.reread {
        case .everything: true
        case .parts(let parts): parts.rows.items.contains(id) || parts.rows.removedItems.contains(id)
        }
    }

    private static func touchesQueue(_ update: CopyUpdate) -> Bool {
        switch update.reread {
        case .everything: true
        case .parts(let parts): parts.queue
        }
    }

    // MARK: Saving

    /// The edit that changes only the fields `edit` names.
    static func change(_ edit: DocumentEdit, titleField: String?, bodyField: String?, version: Int64) -> Edit {
        var properties = JSONObject()
        if let title = edit.title { properties[titleField ?? "title"] = .string(title) }
        if let body = edit.body { properties[bodyField ?? "body"] = .string(body) }
        return Edit(properties: properties, baseVersion: version)
    }

    /// Sends what was written, and waits only as long as the editor should: a Marfa that is slow to answer leaves the
    /// save queued, and the drain carries on.
    private func send() async {
        let keeper = keeper
        let patience = patience
        let first = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        Task {
            _ = await keeper.sendWrites()
            first.continuation.yield()
        }
        let timer = Task {
            try? await Task.sleep(for: patience)
            first.continuation.yield()
        }
        for await _ in first.stream { break }
        timer.cancel()
    }

    private func outcome(of write: String, edit: DocumentEdit) async -> SaveOutcome {
        guard let queued = try? await copy.queue.all().first(where: { $0.id == write }) else {
            // The write is no longer in the queue, which only an answered and forgotten one is.
            return await accepted(edit)
        }
        guard let verdict = queued.verdict else {
            ledger.record(write: write, item: id, edit: edit)
            return .queued
        }
        let result = await Self.outcome(for: verdict, edit: edit, item: id, copy: copy)
        if Self.isFinished(verdict) { _ = try? await copy.queue.forgetAnswered(ids: [write]) }
        return result
    }

    private func accepted(_ edit: DocumentEdit) async -> SaveOutcome {
        .saved(version: (try? await copy.items.get(id))?.version ?? 0)
    }

    static func isFinished(_ verdict: Verdict) -> Bool {
        switch verdict {
        case .accepted, .merged, .conflicted: true
        case .refused, .blocked, .dead: false
        }
    }

    /// What became of a save, from the Marfa's verdict on it.
    static func outcome(
        for verdict: Verdict, edit: DocumentEdit, item: String, copy: WorkingCopy
    ) async -> SaveOutcome {
        switch verdict {
        case .accepted:
            return .saved(version: (try? await copy.items.get(item))?.version ?? 0)
        case .merged(let fields):
            return .merged(version: (try? await copy.items.get(item))?.version ?? 0, fields: fields)
        case .conflicted(let sibling, let fields, _):
            guard let sibling else {
                return .refused(UnsentEdit(edit: edit, reason: SaveWords.keptItsOwn))
            }
            return .keptAsCopy(copyID: sibling, fields: fields)
        case .refused(let refusal):
            if let limit = refusal.requestLimit {
                return .held(UnsentEdit(edit: edit, reason: SaveWords.tooLarge(limit)))
            }
            return .refused(UnsentEdit(edit: edit, reason: SaveWords.refused(refusal)))
        case .blocked(let reason, let refusal):
            if let limit = refusal?.requestLimit {
                return .held(UnsentEdit(edit: edit, reason: SaveWords.tooLarge(limit)))
            }
            return .held(UnsentEdit(edit: edit, reason: SaveWords.blocked(reason)))
        case .dead:
            return .held(UnsentEdit(edit: edit, reason: SaveWords.dead))
        }
    }

    /// The saves of `item` the queue has answered since they were told as queued, each with its edit.
    static func answered(copy: WorkingCopy, item: String, ledger: SettlementLedger) async -> [SaveSettlement] {
        let waiting = ledger.waiting(for: item)
        guard !waiting.isEmpty, let queue = try? await copy.queue.all() else { return [] }
        var settlements: [SaveSettlement] = []
        var finished: [String] = []
        for (id, entry) in waiting.sorted(by: { $0.key < $1.key }) {
            guard let write = queue.first(where: { $0.id == id }) else {
                ledger.settle(id)
                settlements.append(
                    SaveSettlement(
                        edit: entry.edit,
                        outcome: .saved(version: (try? await copy.items.get(item))?.version ?? 0)))
                continue
            }
            guard let verdict = write.verdict else { continue }
            ledger.settle(id)
            if isFinished(verdict) { finished.append(id) }
            settlements.append(
                SaveSettlement(
                    edit: entry.edit, outcome: await outcome(for: verdict, edit: entry.edit, item: item, copy: copy)))
        }
        if !finished.isEmpty { _ = try? await copy.queue.forgetAnswered(ids: finished) }
        return settlements
    }
}

/// The documents of one working copy.
public struct MarfaDocuments: ItemDocumentSource {
    let copy: WorkingCopy
    let keeper: any CopyKeeping
    let ledger = SettlementLedger()
    let patience: Duration

    /// - Parameter patience: How long a save waits for the Marfa to answer before it reports the save as queued.
    public init(copy: WorkingCopy, keeper: (any CopyKeeping)? = nil, patience: Duration = .seconds(5)) {
        self.copy = copy
        self.keeper = keeper ?? PackageCopyKeeper(copy: copy)
        self.patience = patience
    }

    public func document(for id: String) -> any ItemDocument {
        MarfaDocument(id: id, copy: copy, keeper: keeper, ledger: ledger, patience: patience)
    }
}

/// The words that say where a save's text went, for the person to read.
enum SaveWords {
    static let kept = "Your text is kept here."
    static let gone = "This item was deleted, or is no longer on this Mac, so the change was not saved. \(kept)"
    static let notHereYet =
        "This item is not on this Mac yet, so the change was not saved. \(kept) It can be saved once the Marfa has finished filling this Mac."
    static let keptItsOwn =
        "Your Marfa kept its own text for this item and made no copy of yours, so the change was not saved. \(kept)"
    static let dead =
        "Your Marfa kept refusing this change, so it is no longer being sent. \(kept)"

    static func tooLarge(_ limit: RequestLimit) -> String {
        let format = ByteCountFormatter()
        format.countStyle = .file
        let size = format.string(fromByteCount: Int64(clamping: limit.size))
        let most = format.string(fromByteCount: Int64(clamping: limit.limit))
        return "This change is \(size), and your Marfa takes at most \(most) at once, so it was not saved. \(kept)"
    }

    static func refused(_ refusal: Refusal) -> String {
        if refusal.trashed { return "This item is in the bin, so the change was not saved. \(kept)" }
        if let grant = refusal.grant {
            return "Your sign-in does not allow changing \(grant.name), so the change was not saved. \(kept)"
        }
        if let field = refusal.fields.first {
            return "Your Marfa did not accept \(field.field): \(field.message) \(kept)"
        }
        let why = refusal.message ?? refusal.reason
        return "Your Marfa refused the change: \(why) \(kept)"
    }

    static func refused(_ error: MarfaError) -> String {
        "The change could not be kept: \(error.fixedText.sentence). \(kept)"
    }

    static func blocked(_ reason: BlockedReason) -> String {
        let why =
            switch reason {
            case .credentialRefused: "your sign-in no longer works, so sign in again to send it"
            case .keySpent, .failingAlone: "your Marfa could not take it as sent, and it has been set aside"
            case .ancestorUnavailable: "the item it belongs to is not available"
            case .conflictUnresolved: "the item changed on your Marfa and the conflict is not settled"
            case .instanceChanged: "it was written for another Marfa"
            case .recordUnread, .serverRestored: "your Marfa was restored to an earlier point"
            }
        return "This change has not been sent: \(why). \(kept)"
    }
}
