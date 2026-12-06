import BrowserCore
import Foundation
import Marfa
import Observation

/// What the status popover reads of the copy: the first fill, when the copy last caught up, and the writes the Marfa has
/// not taken.
///
/// It keeps no queue of its own. Counts, fill and time come from ``SyncStatus``, the held writes from the copy's queue,
/// and Send Again goes through the keeper, the app's one path that sends.
@MainActor
@Observable
public final class MarfaChanges: ChangeReading {
    private let copy: WorkingCopy
    private let keeper: any CopyKeeping
    private let sync: SyncStatus

    public init(copy: WorkingCopy, keeper: any CopyKeeping, sync: SyncStatus) {
        self.copy = copy
        self.keeper = keeper
        self.sync = sync
    }

    public var counts: ChangeCounts { ChangeCounts(waiting: sync.unsent, refused: sync.refused) }

    public var catchUp: CatchUp? {
        sync.fill.map {
            CatchUp(have: Int(clamping: $0.listed), expected: $0.expected.map { Int(clamping: $0) })
        }
    }

    public var lastCaughtUp: Date? { sync.lastCaughtUp }

    public func heldChanges() async throws -> [HeldChange] {
        let queue = try await copy.queue.all()
        let held = HeldWrite.unsent(in: queue)
        guard !held.isEmpty else { return [] }
        let ids = Array(Set(held.compactMap(\.itemID))).sorted()
        var items: [String: Item] = [:]
        if !ids.isEmpty {
            for item in try await copy.items.get(ids, includingBin: true).rows { items[item.id] = item }
        }
        var fields: [String: ItemType] = [:]
        for type in Set(items.values.map(\.type)) {
            if let found = try? await copy.catalog.itemType(type) { fields[type] = found }
        }
        return Self.changes(
            of: held, in: queue,
            items: items.mapValues { ItemFacts(title: $0.title, type: $0.type) },
            fields: fields.mapValues { FieldNames(title: $0.titleField, body: $0.bodyField) })
    }

    public func sendAgain(_ id: String) async {
        await keeper.sendAgain(id)
        await sync.refreshCounts()
    }

    /// What the copy holds of an item that a change is to.
    struct ItemFacts: Equatable {
        var title: String?
        var type: String
    }

    /// The names of the properties that hold an item type's title and text.
    struct FieldNames: Equatable {
        var title: String?
        var body: String?
    }

    /// The changes for `held`, with the text a change that will not go carried, byte for byte.
    static func changes(
        of held: [HeldWrite], in queue: [QueuedWrite], items: [String: ItemFacts], fields: [String: FieldNames]
    ) -> [HeldChange] {
        let writes = Dictionary(queue.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return held.compactMap { held in
            guard let write = writes[held.id] else { return nil }
            let item = held.itemID.flatMap { items[$0] }
            let goes = held.standing.willSend
            return HeldChange(
                id: held.id, itemID: held.itemID, itemTitle: item?.title, itemType: item?.type,
                what: what(of: write), standing: goes ? .waiting : .refused,
                reason: goes ? nil : HeldReasons.why(held, verdict: write.verdict),
                canSendAgain: canSendAgain(write.verdict),
                text: goes ? nil : keptText(of: write, names: item.flatMap { fields[$0.type] }))
        }
    }

    /// Whether the copy lets the write go again: one it set aside, blocked or dead, for a reason a send can clear.
    ///
    /// A write the Marfa refused is not sent again, and one blocked for a sign-in that does not allow it is blocked again.
    static func canSendAgain(_ verdict: Verdict?) -> Bool {
        switch verdict {
        case .dead?: true
        case .blocked(let reason, let refusal)?: reason != .credentialRefused && refusal?.grant == nil
        default: false
        }
    }

    /// A word for what the write changes.
    static func what(of write: QueuedWrite) -> String {
        switch write.kind {
        case .createItem: Words.changeNew.string
        case .updateItem:
            write.body["properties"]?.object?.isEmpty == false ? Words.changeText.string : Words.changeDetails.string
        case .replaceTags, .addTag, .removeTag: Words.changeTag.string
        case .deleteItem, .trashNamedItem: Words.changeBin.string
        case .restoreItem: Words.changeRestore.string
        case .transitionItem: Words.changeType.string
        case .createEdge, .updateEdge, .deleteEdge: Words.changeLink.string
        case .uploadBlob: Words.changeFile.string
        case .writeExtension, .deleteExtension, .writeRows, .undoRows: Words.changeOther.string
        }
    }

    /// The title and text the write carried, or `nil` where it carried neither.
    static func keptText(of write: QueuedWrite, names: FieldNames?) -> KeptText? {
        guard write.kind == .createItem || write.kind == .updateItem,
            let properties = write.body["properties"]?.object
        else { return nil }
        let title = properties[names?.title ?? "title"]?.string
        let body = properties[names?.body ?? "body"]?.string
        guard title != nil || body != nil else { return nil }
        return KeptText(title: title, body: body)
    }
}

/// Why a write the Marfa has not taken is not going, in words for the person.
enum HeldReasons {
    static func why(_ held: HeldWrite, verdict: Verdict?) -> String? {
        switch held.standing {
        case .waiting: nil
        case .waitingForSignIn: Words.saveBlockedCredentialRefused.string
        case .needsPermission(let grant): Words.saveBlockedGrant(SignOutQuestion.words(for: grant))
        case .waitingOn: Words.heldWaitingOn.string
        case .refused:
            if case .refused(let refusal)? = verdict { why(refusal) } else { nil }
        case .held:
            switch verdict {
            case .blocked(let reason, let refusal)?: why(blocked: reason, refusal: refusal)
            case .dead?: Words.saveDead.string
            default: nil
            }
        }
    }

    static func why(_ refusal: Refusal) -> String {
        if refusal.trashed { return Words.saveInBin.string }
        if let grant = refusal.grant { return Words.saveRefusedGrant(SignOutQuestion.words(for: grant)) }
        if let field = refusal.fields.first { return Words.saveRefusedField(field.field, message: field.message) }
        return Words.saveRefusedWhy(refusal.message ?? refusal.reason)
    }

    static func why(blocked reason: BlockedReason, refusal: Refusal?) -> String {
        if let grant = refusal?.grant { return Words.saveBlockedGrant(SignOutQuestion.words(for: grant)) }
        switch reason {
        case .credentialRefused: return Words.saveBlockedCredentialRefused.string
        case .keySpent: return Words.saveBlockedKeySpent.string
        case .failingAlone: return Words.saveBlockedFailingAlone.string
        case .ancestorUnavailable: return Words.saveBlockedAncestorUnavailable.string
        case .conflictUnresolved: return Words.saveBlockedConflictUnresolved.string
        case .instanceChanged: return Words.saveBlockedInstanceChanged.string
        case .recordUnread: return Words.saveBlockedRecordUnread.string
        case .serverRestored: return Words.saveBlockedServerRestored.string
        }
    }
}
