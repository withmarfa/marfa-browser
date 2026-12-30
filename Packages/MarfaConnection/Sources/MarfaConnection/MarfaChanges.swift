import BrowserCore
import Foundation
import Marfa
import Observation

/// What the status popover reads of the copy: the first fill, when the copy last caught up, and the writes the Marfa has
/// not taken.
///
/// It keeps no queue of its own. Counts, fill and time come from ``SyncStatus``, the held writes from the copy's queue,
/// each where the keeper says it stands, and Send Again is a write through the keeper, the app's one path for writes.
@MainActor
@Observable
public final class MarfaChanges: ChangeReading {
    private let copy: WorkingCopy
    private let keeper: any CopyKeeping
    private let sync: SyncStatus
    private let readItems: @Sendable ([String]) async throws -> [Item]

    public convenience init(copy: WorkingCopy, keeper: any CopyKeeping, sync: SyncStatus) {
        self.init(
            copy: copy, keeper: keeper, sync: sync,
            readItems: { ids in try await copy.items.get(ids, includingBin: true).rows })
    }

    /// - Parameter readItems: How the items the changes are to are read for their names.
    init(
        copy: WorkingCopy, keeper: any CopyKeeping, sync: SyncStatus,
        readItems: @escaping @Sendable ([String]) async throws -> [Item]
    ) {
        self.copy = copy
        self.keeper = keeper
        self.sync = sync
        self.readItems = readItems
    }

    public var counts: ChangeCounts { ChangeCounts(unsent: sync.counts.unsent, refused: sync.counts.stuck) }

    public var catchUp: CatchUp? {
        sync.fill.map(CatchUp.init)
    }

    public var lastCaughtUp: Date? { sync.lastCaughtUp }

    /// The changes the copy holds that the Marfa has not taken.
    ///
    /// Only the queue must read: names and field names make the rows kinder, and a change whose names cannot be read is
    /// listed without them.
    public func heldChanges() async throws -> [HeldChange] {
        let queue = try await copy.queue.all()
        let held = HeldWrite.unsent(in: queue, by: keeper.standings(of: queue))
        guard !held.isEmpty else { return [] }
        let ids = Array(Set(held.compactMap(\.itemID))).sorted()
        var items: [String: Item] = [:]
        if !ids.isEmpty, let rows = try? await readItems(ids) {
            for item in rows { items[item.id] = item }
        }
        let writes = Dictionary(queue.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var typeIDs = Set(items.values.map(\.type))
        for change in held {
            guard let write = writes[change.id] else { continue }
            if let type = Self.typeID(of: write, item: change.itemID.flatMap { items[$0] }) { typeIDs.insert(type) }
        }
        var fields: [String: ItemType] = [:]
        for type in typeIDs.sorted() {
            if let found = try? await copy.catalog.itemType(type) { fields[type] = found }
        }
        return Self.changes(
            of: held, in: queue,
            items: items.mapValues { ItemFacts(title: $0.title, type: $0.type) },
            fields: fields.mapValues { type in
                FieldNames(
                    title: type.titleField, body: type.bodyField,
                    labels: Dictionary(type.fields.map { ($0.name, $0.label) }, uniquingKeysWith: { first, _ in first })
                )
            })
    }

    /// Lets the change go again, if the queue still holds it as one that can.
    ///
    /// The row the person tapped may be older than the queue: the Marfa may have answered the write since, or the
    /// copy may hold it differently. The write's answer is read again here, and nothing is released unless it can go.
    /// A blocked write is released only while it is still blocked for that reason.
    ///
    /// The release is a write through the keeper, which sends it soon after and refuses it while the copy closes or
    /// signs out. The counts follow from the keeper's stream.
    ///
    /// - Returns: The words to tell the person when the copy refused the release because it is closing or signing
    ///   out, and `nil` otherwise.
    @discardableResult
    public func sendAgain(_ id: String) async -> String? {
        guard let write = (try? await copy.queue.all())?.first(where: { $0.id == id }),
            Self.canSendAgain(write.verdict)
        else { return nil }
        let verdict = write.verdict
        do {
            try await keeper.write { copy in
                switch verdict {
                case .blocked(let reason, _)?: _ = try await copy.queue.release(id, ifBlockedFor: reason)
                case .dead?: _ = try await copy.queue.release(id)
                default: break
                }
            }
        } catch MarfaError.closed {
            return ErrorWords.copyClosed
        } catch {}
        return nil
    }

    /// What the copy holds of an item that a change is to.
    struct ItemFacts: Equatable {
        var title: String?
        var type: String
    }

    /// The names of the properties that hold an item type's title and text, and the labels of its fields.
    struct FieldNames: Equatable {
        var title: String?
        var body: String?
        var labels: [String: String] = [:]
    }

    /// The changes for `held`, with the text a change that will not go carried, byte for byte.
    ///
    /// A create the copy does not hold as an item takes its type from the write and its title and text field names from
    /// that type's entry in `fields`.
    static func changes(
        of held: [HeldWrite], in queue: [QueuedWrite], items: [String: ItemFacts], fields: [String: FieldNames]
    ) -> [HeldChange] {
        let writes = Dictionary(queue.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return held.compactMap { held in
            guard let write = writes[held.id] else { return nil }
            let item = held.itemID.flatMap { items[$0] }
            let type = item?.type ?? typeID(of: write, item: nil)
            let goes = held.standing.willBeSent
            let names = type.flatMap { fields[$0] }
            let text = goes ? nil : keptText(of: write, names: names)
            return HeldChange(
                id: held.id, itemID: held.itemID, itemTitle: item?.title ?? text?.title, itemType: type,
                what: what(of: write, names: names), standing: goes ? .waiting : .refused,
                reason: goes
                    ? nil
                    : HeldReasons.why(
                        held, verdict: write.verdict,
                        about: .init(
                            write: write, dependency: write.dependsOn.lazy.compactMap { writes[$0] }.first,
                            labels: names?.labels ?? [:])),
                canSendAgain: canSendAgain(write.verdict), canOpen: item != nil && stillStandsFor(write.verdict),
                text: text, queuedAt: date(of: write.queuedAt))
        }
    }

    /// The item type a create names, or the type of `item` where the copy holds it.
    static func typeID(of write: QueuedWrite, item: Item?) -> String? {
        if let item { return item.type }
        guard write.kind == .createItem else { return nil }
        return write.body["type"]?.string
    }

    /// Whether the copy lets the write go again: one it set aside, blocked or dead, for a reason a send can clear.
    ///
    /// A write the Marfa refused is not sent again, and one blocked for a sign-in that does not allow it is blocked again.
    /// One set aside because the Marfa was restored or is not the one the write was made for stays held: sending it
    /// would put the change on a different Marfa or an older state.
    static func canSendAgain(_ verdict: Verdict?) -> Bool {
        switch verdict {
        case .dead?: true
        case .blocked(let reason, let refusal)?:
            reason != .credentialRefused && !staysHeld(reason) && refusal?.grant == nil
        default: false
        }
    }

    /// Whether the copy keeps the write for good, so what it carried is only the person's to copy.
    private static func staysHeld(_ reason: BlockedReason) -> Bool {
        reason == .serverRestored || reason == .instanceChanged
    }

    /// Whether the item in the copy still stands for the write: after a restore or a change of Marfa it does not.
    private static func stillStandsFor(_ verdict: Verdict?) -> Bool {
        if case .blocked(let reason, _)? = verdict { return !staysHeld(reason) }
        return true
    }

    private static func date(of queuedAt: String) -> Date? {
        let style = Date.ISO8601FormatStyle(includingFractionalSeconds: queuedAt.contains("."))
        return try? Date(queuedAt, strategy: style)
    }

    /// A word for what the write changes: Text for a title or text, or the labels of the other properties it sets or
    /// clears.
    static func what(of write: QueuedWrite, names: FieldNames? = nil) -> String {
        switch write.kind {
        case .createItem: return Words.changeNew.string
        case .updateItem:
            let set = write.body["properties"]?.object?.members.map(\.key) ?? []
            let cleared = write.body["clear_properties"]?.array?.compactMap(\.string) ?? []
            let text = textFields(names)
            if set.contains(where: text.contains) { return Words.changeText.string }
            let named = set + cleared
            guard !named.isEmpty else { return Words.changeDetails.string }
            return ListFormatter.localizedString(byJoining: named.map { names?.labels[$0] ?? $0 })
        case .replaceTags, .addTag, .removeTag: return Words.changeTag.string
        case .deleteItem, .trashNamedItem: return Words.changeBin.string
        case .restoreItem: return Words.changeRestore.string
        case .transitionItem: return Words.changeType.string
        case .createEdge, .updateEdge, .deleteEdge: return Words.changeLink.string
        case .uploadBlob: return Words.changeFile.string
        case .writeExtension, .deleteExtension, .writeRows, .undoRows: return Words.changeOther.string
        }
    }

    /// The names of the properties that hold the title and the text: the type's, or `title` and `body` without them.
    private static func textFields(_ names: FieldNames?) -> Set<String> {
        guard let names else { return ["title", "body"] }
        return Set([names.title, names.body].compactMap(\.self))
    }

    /// The title, text and other property values the write carried, or `nil` where it carried none.
    ///
    /// With the type's field names, only those fields are the title and text; without them, `title` and `body`. Every
    /// other property is kept under its label, so a refused property change can be got back too.
    static func keptText(of write: QueuedWrite, names: FieldNames?) -> KeptText? {
        guard write.kind == .createItem || write.kind == .updateItem,
            let properties = write.body["properties"]?.object
        else { return nil }
        let title = (names == nil ? "title" : names?.title).flatMap { properties[$0]?.string }
        let body = (names == nil ? "body" : names?.body).flatMap { properties[$0]?.string }
        let text = textFields(names)
        let others = properties.members.filter { !text.contains($0.key) }.map { member in
            KeptText.Property(
                name: names?.labels[member.key] ?? member.key, value: member.value.string ?? member.value.description)
        }
        guard title != nil || body != nil || !others.isEmpty else { return nil }
        return KeptText(title: title, body: body, properties: others)
    }
}

/// Why a write the Marfa has not taken is not going, in words for the person.
enum HeldReasons {
    /// What a refused write was, for words that say what was not saved: its kind, the write it waited for, and the labels
    /// of its item type's fields.
    struct Write {
        var kind: WriteKind?
        var waitedFor: WriteKind?
        var waitsForAnother = false
        var labels: [String: String] = [:]

        init(write: QueuedWrite? = nil, dependency: QueuedWrite? = nil, labels: [String: String] = [:]) {
            kind = write?.kind
            waitedFor = dependency?.kind
            waitsForAnother = !(write?.dependsOn.isEmpty ?? true)
            self.labels = labels
        }
    }

    static func why(_ held: HeldWrite, verdict: Verdict?, about write: Write = Write()) -> String? {
        switch held.standing {
        case .willSend, .willRelease: nil
        case .waitsForSignIn: Words.saveBlockedCredentialRefused.string
        case .needsPermission(let grant): Words.saveBlockedGrant(SignOutQuestion.words(for: grant))
        case .sourceUnclaimed(let source): Words.saveBlockedSource(source)
        case .waitsOn: Words.heldWaitingOn.string
        case .refused:
            if case .refused(let refusal)? = verdict { why(refusal, about: write) } else { nil }
        case .dead: Words.saveDead.string
        case .blocked(let reason):
            if case .blocked(_, let refusal)? = verdict {
                why(blocked: reason, refusal: refusal)
            } else {
                why(blocked: reason, refusal: nil)
            }
        }
    }

    /// Why the Marfa, or this Mac before sending, did not take a write, in words that name no internal part.
    ///
    /// A refusal with no code and no message is the copy's own: it did not send the write, because a write it waited for
    /// was not saved, or because it has not read the item it deletes. The Marfa's own message is written for a person, so
    /// it is shown in full where no plainer words fit its code.
    static func why(_ refusal: Refusal, about write: Write = Write()) -> String {
        if refusal.trashed { return Words.saveInBin.string }
        if let grant = refusal.grant { return Words.saveRefusedGrant(SignOutQuestion.words(for: grant)) }
        if let fault = refusal.fields.first, let field = field(at: fault.field) {
            return Words.saveRefusedField(write.labels[field] ?? field, message: fault.message)
        }
        guard let code = refusal.code else {
            if let message = refusal.message { return Words.saveRefusedWhy(message) }
            if write.waitsForAnother { return Words.saveNotSentWaitedFor(waited(write.waitedFor)) }
            return write.kind == .deleteItem ? Words.saveNotSentUnread.string : Words.saveNotSent.string
        }
        switch code {
        case "item_not_found", "not_found": return Words.saveRefusedMissing.string
        case "unknown_type", "type_not_found": return Words.saveRefusedType.string
        case "invalid_transition": return Words.saveRefusedTransition.string
        case "edge_cycle", "edge_constraint_violation", "edge_type_not_permitted", "edge_not_found":
            return Words.saveRefusedLink.string
        default: return refusal.message.map(Words.saveRefusedWhy) ?? Words.saveRefusedPlain.string
        }
    }

    /// The name of the item's property `pointer` leads into, or of its own field, such as `tags`.
    private static func field(at pointer: String) -> String? {
        let steps = JSONPointer.steps(pointer)
        let name = steps.first == "properties" ? steps.dropFirst().first : steps.first
        return name?.isEmpty == false ? name : nil
    }

    /// The thing a write waited for, as the words a reason names it by.
    private static func waited(_ kind: WriteKind?) -> String {
        switch kind {
        case .createItem?: Words.waitedForItem.string
        case .uploadBlob?: Words.waitedForFile.string
        case .createEdge?: Words.waitedForLink.string
        default: Words.waitedForChange.string
        }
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

extension CatchUp {
    init(_ fill: FillProgress) {
        self.init(have: Int(clamping: fill.listed), expected: fill.expected.map { Int(clamping: $0) })
    }
}
