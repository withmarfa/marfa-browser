import Foundation
import Marfa
import MarfaAPI
import MarfaTypes
import Observation

/// Where the types come from.
protocol OwnerTypeSource: Sendable {
    /// The Marfa's item types, read from the Marfa now.
    func itemTypes() async throws -> [ItemType]
    /// The item types the copy on this Mac holds, which can be minutes behind the Marfa.
    func heldItemTypes() async throws -> [ItemType]
}

/// Where the owner's item counts by type are read from.
protocol OwnerCountSource: Sendable {
    /// How many items of each type the Marfa holds, by the type's ID: in every state, or only those neither archived
    /// nor in the Bin.
    func typeCounts(everyState: Bool) async throws -> [String: Int]
}

/// Where a type sits on the page.
enum TypeGroup: String, Hashable, Sendable, CaseIterable {
    /// The owner's own, `user.*`.
    case yours
    /// Made by an app or a key.
    case fromApps
    /// Installed with a plugin.
    case fromPlugins
    /// Shipped with Marfa.
    case builtIn
}

/// One row of the type list.
struct TypeRow: Hashable, Sendable, Identifiable {
    let type: ItemType
    let group: TypeGroup

    var id: String { type.id }
    /// What the type is called to the owner.
    var title: String { type.label ?? type.id }
}

/// A change to one type's definition.
enum TypeEdit: Hashable, Sendable {
    case label(String)
    case plural(String)
    case description(String)
    /// How many whole days a feed item stays; `nil` keeps them.
    case feedDays(Int?)
    case addField(NewTypeField)
}

struct NewTypeField: Hashable, Sendable {
    var name: String
    var label: String
    /// The Marfa's name for the field's kind, such as `string`, `integer` or `enum`.
    var kind: String
    var choices: [String]
    var isRequired: Bool
    var isSearchable: Bool
}

/// A type the owner makes, under `user.`.
struct NewType: Hashable, Sendable {
    /// What follows `user.`: dot-separated parts, each starting with a lower case letter, then lower case letters, digits,
    /// hyphens or underscores (see ``NewTypeDraft/isValidName(_:)``).
    var name: String
    var label: String
    /// Empty leaves it to the Marfa, which makes one from the label.
    var plural: String
    var icon: String?
    /// The type this one is based on; `nil` bases it on nothing.
    var parent: String?

    init(name: String, label: String, plural: String = "", icon: String? = nil, parent: String? = nil) {
        self.name = name
        self.label = label
        self.plural = plural
        self.icon = icon
        self.parent = parent
    }

    var id: String { "user.\(name)" }

    /// Whether `type`, which has this ID, is what the Marfa makes from it.
    func isMade(as type: ItemType) -> Bool {
        TypeEdit.label(label).isMade(on: type) && TypeEdit.plural(plural).isMade(on: type)
            && (icon == nil || type.icon == icon) && type.parent == parent && type.description == nil
            && type.fields.allSatisfy { $0.declaredBy != id }
    }
}

/// The three texts of a type that the owner can change from the type's page.
struct TypeWords: Hashable, Sendable {
    var label: String
    var plural: String
    var description: String

    init(label: String, plural: String, description: String) {
        self.label = label
        self.plural = plural
        self.description = description
    }

    init(_ type: ItemType) {
        self.init(label: type.label ?? "", plural: type.plural, description: type.description ?? "")
    }
}

/// What the owner types about one type, kept until it is saved.
///
/// It remembers what the Marfa held when it started (``base`` and ``revision``). A save is for that revision and sends only
/// the words that differ from ``base``, so a word another sign-in changed too is refused, and a word the owner left alone
/// is never written back over the Marfa's.
struct TypeTextDraft: Hashable, Sendable {
    var label: String
    var plural: String
    var description: String
    /// The words the Marfa held when the draft started, or when it was last rebased.
    private(set) var base: TypeWords
    /// The revision the Marfa held them at.
    private(set) var revision: String?

    init(_ type: ItemType) {
        let words = TypeWords(type)
        label = words.label
        plural = words.plural
        description = words.description
        base = words
        revision = type.revision
    }

    /// The words as the owner has them now.
    var words: TypeWords { TypeWords(label: label, plural: plural, description: description) }

    /// Whether the owner changed any word from what the draft started with.
    var hasChanges: Bool { words != base }

    /// Takes the Marfa's current type as the new start.
    ///
    /// A word the owner did not touch takes its current value; a word the owner changed stays as typed.
    mutating func rebase(onto type: ItemType) {
        let current = TypeWords(type)
        if label == base.label { label = current.label }
        if plural == base.plural { plural = current.plural }
        if description == base.description { description = current.description }
        base = current
        revision = type.revision
    }

    /// Records that the Marfa now holds `edits` as the start of the draft, so the owner's other words stay changed.
    mutating func rebase(after edits: [TypeEdit]) {
        for edit in edits {
            switch edit {
            case .label(let text): base.label = text
            case .plural(let text): base.plural = text
            case .description(let text): base.description = text
            default: break
            }
        }
    }

    /// Starts again from the type the Marfa holds now, unless another sign-in changed a word the owner is changing.
    ///
    /// A word the Marfa holds as the owner typed it needs no more saving: a save can be made and its answer lost.
    mutating func follow(_ type: ItemType) {
        let current = TypeWords(type)
        let isDisputed = [\TypeWords.label, \.plural, \.description].contains { word in
            let (typed, start, now) = (words[keyPath: word], base[keyPath: word], current[keyPath: word])
            return typed != start && now != start && now != typed
        }
        if !isDisputed { rebase(onto: type) }
    }
}

/// What the Marfa holds for a type that changed while the owner was changing it.
struct TypeConflict: Hashable, Sendable {
    let current: ItemType?
    let revision: String?
}

/// The part of a type a change is for, so a refusal shows under the row that asked for it.
enum TypeChange: Hashable, Sendable {
    /// The label, plural or description.
    case words
    case icon
    /// The fields of the type.
    case field
    /// How long feed items stay.
    case feed
    case delete
    /// The type the New Type sheet makes.
    case create

    /// The part of the type the edits are for.
    static func of(_ edits: [TypeEdit]) -> TypeChange {
        guard let first = edits.first else { return .words }
        switch first {
        case .label, .plural, .description: return .words
        case .feedDays: return .feed
        case .addField: return .field
        }
    }
}

/// Why a change to one type was not made, and the part of the type it was for.
struct TypeProblem: Sendable {
    let change: TypeChange
    let failure: OwnerFailure
}

/// The types of the Marfa: the list with counts and where each came from, one type's words, fields, icon and feed window,
/// and making and deleting a type.
///
/// The page reads the types from the Marfa, because the copy on this Mac can be minutes behind a change just made. A change
/// is for the revision the page read, and a draft for the revision it started with. If another sign-in changed the type
/// meanwhile, nothing is written, the owner's draft stays and ``conflicts`` holds what the Marfa holds now. The owner then
/// keeps their words on top of the current type (``keepMine(_:)``) or takes the current one (``useCurrent(_:)``).
@MainActor @Observable
final class TypesModel: OwnerDraftHolding {
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var rows: [TypeRow] = []
    private(set) var problem: OwnerFailure?
    /// Why the last change to one type was not made, by the type.
    private(set) var problems: [String: TypeProblem] = [:]
    private(set) var conflicts: [String: TypeConflict] = [:]
    /// How many items each type holds in every state, by the type's ID, or `nil` where no read has answered yet.
    private(set) var counts: [String: Int]?
    /// How many items a type's list shows, by the type's ID: the type's and its subtypes', neither archived nor in the
    /// Bin. `nil` where no read has answered yet.
    private(set) var listedCounts: [String: Int]?
    var drafts: [String: TypeTextDraft] = [:]
    /// What the owner has typed in the New Type sheet.
    ///
    /// Create makes the type from it; Cancel empties it. A type is never made from it any other way, so a quit does not
    /// make one.
    var newType = NewTypeDraft()
    private(set) var isWorking = false

    private let context: OwnerContext
    private let source: any OwnerTypeSource
    private let itemCounts: (any OwnerCountSource)?
    private var slot = DraftSlot()
    /// The last change asked for on each type, which the next one waits for.
    private var turns: [String: Task<OwnerFailure?, Never>] = [:]
    /// How many changes the Marfa was sent, so a read that began before one is not shown after it.
    private var changesSent = 0
    /// Whether the Marfa has answered with its types, so the copy may be behind what the page shows.
    private var hasReadMarfa = false

    /// The prefix of the types an app keeps for itself, which the page leaves off the list. `system.*` is machinery and is always
    /// left off.
    private let ownVendor: String?

    init(
        context: OwnerContext, source: any OwnerTypeSource, itemCounts: (any OwnerCountSource)? = nil,
        ownVendor: String? = nil
    ) {
        self.context = context
        self.source = source
        self.itemCounts = itemCounts
        self.ownVendor = ownVendor
    }

    var allowance: OwnerAllowance { context.allowance(of: .schemaWrite) }
    var canChange: Bool { allowance.isAllowed }

    /// How many items the type holds, or `nil` where the count is not known.
    func count(of id: String) -> Int? { counts?[id] }

    /// How many items the type's list shows, or `nil` where the count is not known.
    func listedCount(of id: String) -> Int? { listedCounts?[id] }

    func rows(in group: TypeGroup) -> [TypeRow] { rows.filter { $0.group == group } }
    func row(_ id: String) -> TypeRow? { rows.first { $0.id == id } }

    /// What cannot change about a type, in the owner's words, or `nil` where all of it can.
    func fixedLine(of row: TypeRow) -> String? {
        switch row.group {
        case .yours: nil
        case .fromApps:
            Words.typeFromApps.string
        case .fromPlugins:
            Words.typeFromPlugins.string
        case .builtIn:
            Words.typeFromMarfa.string
        }
    }

    func reload() async { await refresh() }

    /// Reads the types again, and answers them, or `nil` where the read did not work.
    @discardableResult
    private func refresh() async -> [ItemType]? {
        if rows.isEmpty { load = .loading }
        let sentBefore = changesSent
        let result = await context.callAny { _ in try await readTypes() }
        guard case .success(let types) = result else {
            if case .failure(let failure) = result { load = load.after(failure) }
            return nil
        }
        // A count read that fails keeps the counts last read, so a type that holds items is not taken for an empty one.
        if let itemCounts {
            if let fresh = try? await itemCounts.typeCounts(everyState: true) { counts = fresh }
            if let fresh = try? await itemCounts.typeCounts(everyState: false) {
                listedCounts = Self.familyCounts(fresh, types: types)
            }
        }
        guard changesSent == sentBefore else { return await refresh() }
        show(types)
        load = .loaded
        return types
    }

    /// The Marfa's types or, where it can't answer now and never has, the ones the copy holds.
    private func readTypes() async throws -> [ItemType] {
        do {
            let types = try await source.itemTypes()
            hasReadMarfa = true
            return types
        } catch let error as MarfaError where error.isTransient && !hasReadMarfa {
            guard let held = try? await source.heldItemTypes(), !held.isEmpty else { throw error }
            return held
        }
    }

    /// Puts `types` on the page and moves the drafts on to them.
    ///
    /// A draft with nothing left to save goes, and the reason its save did not work with it.
    private func show(_ types: [ItemType]) {
        let shown = types.filter { !Self.isHidden($0.id, ownVendor: ownVendor) }
        rows = shown.map { TypeRow(type: $0, group: Self.group(of: $0)) }.sorted {
            $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
        for type in types { drafts[type.id]?.follow(type) }
        drafts = drafts.filter { $0.value.hasChanges }
        problems = problems.filter { $0.value.change != .words || drafts[$0.key] != nil }
    }

    /// Each type's count with its subtypes' counts added, as a list of the type shows them.
    static func familyCounts(_ counts: [String: Int], types: [ItemType]) -> [String: Int] {
        let parents = Dictionary(types.map { ($0.id, $0.parent) }, uniquingKeysWith: { first, _ in first })
        var totals = Dictionary(types.map { ($0.id, 0) }, uniquingKeysWith: { first, _ in first })
        for (id, count) in counts {
            var next: String? = id
            var seen: Set<String> = []
            while let current = next, seen.insert(current).inserted {
                totals[current, default: 0] += count
                next = parents[current] ?? nil
            }
        }
        return totals
    }

    static func isHidden(_ id: String, ownVendor: String?) -> Bool {
        if id.hasPrefix("system.") { return true }
        guard let ownVendor, !ownVendor.isEmpty else { return false }
        return id == ownVendor || id.hasPrefix(ownVendor + ".")
    }

    static func group(of type: ItemType) -> TypeGroup {
        switch type.origin {
        case .plugin: .fromPlugins
        case .platform: .builtIn
        case .registered, .unknown: type.id.hasPrefix("user.") ? .yours : .fromApps
        }
    }

    // MARK: Words

    /// The owner's words for a type, started from what the Marfa holds.
    func draft(for id: String) -> TypeTextDraft? {
        if let draft = drafts[id] { return draft }
        guard let row = row(id) else { return nil }
        let draft = TypeTextDraft(row.type)
        drafts[id] = draft
        return draft
    }

    /// Whether a quit or a sign-out has something to keep: a word the owner changed, or a New Type the owner has started.
    var hasUnsavedDraft: Bool { newType.isStarted || drafts.values.contains { $0.hasChanges } }

    func registerDrafts() { slot.register("Type words", holder: self, in: context) }

    @discardableResult func unregisterDrafts() -> Task<Void, Never>? { slot.unregister(from: context) }

    /// Saves every changed word of every type.
    ///
    /// A draft the owner did not change is never saved, and no sign-in is offered while the app quits. A type is never made
    /// here: making one needs the owner's Create in the New Type sheet. A started New Type is not made either, and is
    /// returned as a failure so the quit lists it and the owner keeps the text.
    ///
    /// The drafts of a refused save stay as typed.
    func saveDraft() async -> OwnerFailure? {
        var first: OwnerFailure?
        if newType.isStarted { first = .rejected(Words.typeCreateFirst.string) }
        for id in drafts.keys.sorted() where drafts[id]?.hasChanges == true {
            if let failure = await saveWords(of: id, asking: false), first == nil { first = failure }
        }
        return first
    }

    /// Makes the type the New Type sheet holds, when it is valid, and empties the sheet once it is made.
    ///
    /// An invalid one is not made and says why, and the sheet keeps what was typed.
    @discardableResult
    func makeNewType() async -> OwnerFailure? {
        let draft = newType
        guard draft.isStarted else { return nil }
        guard draft.isValid else { return .rejected(Words.typeNameRule.string) }
        let failure = await make(draft.type)
        if failure == nil { newType = NewTypeDraft() }
        return failure
    }

    /// Cancel in the New Type sheet: the typed type is dropped, and nothing is made.
    func cancelNewType() {
        newType = NewTypeDraft()
    }

    /// Saves the words the owner changed in the draft for `id`, for the revision the draft started with.
    ///
    /// A word the owner left alone is not sent, so a change another sign-in made to it stays. A save asked for while another
    /// is under way sends what that one left.
    @discardableResult
    func saveWords(of id: String) async -> OwnerFailure? { await saveWords(of: id, asking: true) }

    private func saveWords(of id: String, asking: Bool) async -> OwnerFailure? {
        guard drafts[id]?.hasChanges == true else { return nil }
        if let refusal = refusal(of: id, .words) { return refusal }
        return await inTurn(id, asking: asking) { [self] in
            guard let draft = drafts[id], draft.hasChanges else { return nil }
            var edits: [TypeEdit] = []
            if draft.label != draft.base.label { edits.append(.label(draft.label)) }
            if draft.plural != draft.base.plural { edits.append(.plural(draft.plural)) }
            if draft.description != draft.base.description { edits.append(.description(draft.description)) }
            return await send(edits, to: id, at: draft.revision)
        }
    }

    /// Takes the Marfa's current type in place of the owner's draft, after a conflict.
    func useCurrent(_ id: String) {
        guard let current = conflicts[id]?.current else { return }
        drafts[id] = TypeTextDraft(current)
        conflicts[id] = nil
        problems[id] = nil
    }

    /// Keeps the owner's words on top of the Marfa's current type, after a conflict, so the next save can go through.
    ///
    /// A word the owner did not touch takes the current value, and a word they changed stays as typed.
    func keepMine(_ id: String) {
        guard let current = conflicts[id]?.current, var draft = drafts[id] else { return }
        draft.rebase(onto: current)
        drafts[id] = draft
        conflicts[id] = nil
        problems[id] = nil
    }

    // MARK: Changing one type

    /// Makes `edits` to the type `id`, and answers why it was not saved, or `nil`.
    ///
    /// Only the words the edits name move in a draft the owner holds for the type, so an unrelated success never drops what
    /// they typed.
    @discardableResult
    func change(_ id: String, _ edits: [TypeEdit]) async -> OwnerFailure? {
        if let refusal = refusal(of: id, .of(edits)) { return refusal }
        return await inTurn(id) { [self] in await send(edits, to: id, at: row(id)?.type.revision) }
    }

    /// Why the owner cannot change the type at all, before anything is sent, or `nil`.
    private func refusal(of id: String, _ change: TypeChange) -> OwnerFailure? {
        guard let held = row(id) else { return .notFound }
        guard canChange else { return fail(id, change, .notPermitted(InstancePermission.schemaWrite.rawValue)) }
        guard held.group == .yours || held.group == .fromApps else {
            return fail(id, change, .failed(fixedLine(of: held) ?? ""))
        }
        return nil
    }

    /// Runs a change to a type once the ones asked for before it are done, so no two are sent at the same revision.
    private func inTurn(
        _ id: String, asking: Bool = true, _ change: @escaping @MainActor () async -> OwnerFailure?
    ) async -> OwnerFailure? {
        let turn = Task { [earlier = turns[id]] in
            _ = await earlier?.value
            return await change()
        }
        turns[id] = turn
        let failure = await turn.value
        if asking, let failure { await context.askForMore(failure) }
        return failure
    }

    /// Makes `edits` on the definition the type itself declares, and sends the whole of it back for `revision`.
    private func send(_ edits: [TypeEdit], to id: String, at revision: String?) async -> OwnerFailure? {
        guard let held = row(id)?.type else { return .notFound }
        let kind = TypeChange.of(edits)
        // The definition does not name the fields the type inherits.
        for case .addField(let field) in edits where held.fields.contains(where: { $0.name == field.name }) {
            return fail(id, kind, .rejected(Words.typeChangeFailed.string))
        }
        isWorking = true
        defer { isWorking = false }
        problems[id] = nil
        let instance = context.instanceID
        var isSent = false
        let result = await context.call { server throws(MarfaError) -> ItemType? in
            var definition = try await server.definition(ofItemType: id)
            // The Marfa compares only the revision, and a type changed back to what it was has the revision it had. A
            // definition read between the two would then replace it.
            guard definition["revision"]?.string == revision else {
                throw .versionConflict(message: "the type changed since the page read it", server: nil)
            }
            for edit in edits { Self.apply(edit, to: &definition) }
            isSent = true
            do throws(MarfaError) {
                let answer = try await server.replace(itemType: id, with: definition, expecting: instance)
                return Self.type(held, with: edits, answered: answer)
            } catch {
                // The type was replaced, and only the answer could not be read.
                guard case .decoding = error else { throw error }
                return nil
            }
        }
        changesSent += 1
        switch result {
        case .success(let type):
            settle(edits, of: id, at: revision, as: type)
            await refresh()
            return nil
        case .failure(let failure):
            // The Marfa can make a change whose answer is then lost, so what it holds now decides.
            if isSent || failure.isConflict, let current = await readCurrent(id, after: failure),
                edits.allSatisfy({ $0.isMade(on: current) })
            {
                settle(edits, of: id, at: revision, as: current)
                return nil
            }
            return fail(id, kind, failure)
        }
    }

    /// Records that the Marfa made `edits` to a type that was at `revision`, and shows the type as it is now where that is
    /// known.
    private func settle(_ edits: [TypeEdit], of id: String, at revision: String?, as type: ItemType?) {
        conflicts[id] = nil
        drafts[id]?.rebase(after: edits)
        guard let type else { return }
        if drafts[id]?.revision == revision { drafts[id]?.rebase(onto: type) }
        show(rows.map { $0.id == id ? type : $0.type })
    }

    private func fail(_ id: String, _ change: TypeChange, _ failure: OwnerFailure) -> OwnerFailure {
        problems[id] = TypeProblem(change: change, failure: failure)
        problem = failure
        return failure
    }

    /// Reads the type as the Marfa holds it now, and keeps it as the conflict where that is why a change failed.
    @discardableResult
    private func readCurrent(_ id: String, after failure: OwnerFailure) async -> ItemType? {
        guard let types = await refresh() else { return nil }
        let current = types.first { $0.id == id }
        if failure.isConflict { conflicts[id] = TypeConflict(current: current, revision: current?.revision) }
        return current
    }

    // MARK: Icon

    /// Sets the icon the owner's type shows, or with `nil` removes the owner's and shows the author's again.
    ///
    /// A refusal is kept as the type's problem.
    @discardableResult
    func setIcon(_ icon: String?, of id: String) async -> OwnerFailure? {
        if let refusal = refusal(of: id, .icon) { return refusal }
        return await inTurn(id) { [self] in
            problems[id] = nil
            let result = await context.call { server throws(MarfaError) in
                try await server.setTypeIcon(icon, ofType: id)
            }
            changesSent += 1
            let types = await refresh()
            guard case .failure(let failure) = result else { return nil }
            // As for any change, the answer may be lost though the Marfa set the icon.
            if let icon, types?.first(where: { $0.id == id })?.icon == icon { return nil }
            return fail(id, .icon, failure)
        }
    }

    // MARK: Making and deleting

    /// Makes a type of the owner's.
    ///
    /// The Marfa checks it first, and a refusal keeps what the owner typed.
    @discardableResult
    func make(_ new: NewType) async -> OwnerFailure? {
        guard canChange else { return fail(new.id, .create, .notPermitted(InstancePermission.schemaWrite.rawValue)) }
        isWorking = true
        defer { isWorking = false }
        problem = nil
        let definition: Components.Schemas.TypeDefinitionInput
        do {
            definition = try Self.definition(of: new)
        } catch {
            return fail(new.id, .create, .rejected(Words.typeNameRule.string))
        }
        let client = Client(context.server)
        let checked = await context.callAny { _ in _ = try await client.check(itemType: definition) }
        if case .failure(let failure) = checked { return fail(new.id, .create, failure) }
        let result = await context.callAny { _ in _ = try await client.register(itemType: definition) }
        changesSent += 1
        let types = await refresh()
        guard case .failure(let failure) = result else { return nil }
        // The Marfa can make a type whose answer is then lost, so what it holds now decides.
        if let made = types?.first(where: { $0.id == new.id }), new.isMade(as: made) { return nil }
        await context.askForMore(failure)
        return fail(new.id, .create, failure)
    }

    /// Deletes a type no item, type or setting uses. `force` is for a type the Marfa says is in use, after the owner agreed to
    /// leave the items and settings naming it as they are.
    @discardableResult
    func delete(_ id: String, force: Bool = false) async -> OwnerFailure? {
        if let refusal = refusal(of: id, .delete) { return refusal }
        return await inTurn(id) { [self] in
            isWorking = true
            defer { isWorking = false }
            let client = Client(context.server)
            let revision = row(id)?.type.revision
            let result = await context.callAny { _ in
                try await client.delete(itemType: id, force: force, revision: revision)
            }
            changesSent += 1
            if case .failure(let failure) = result {
                if failure.isConflict { await readCurrent(id, after: failure) }
                return fail(id, .delete, failure)
            }
            problems[id] = nil
            drafts[id] = nil
            show(rows.map(\.type).filter { $0.id != id })
            await refresh()
            return nil
        }
    }
}
