import BrowserCore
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

/// What the owner asks for one type.
enum TypeRequest: Hashable, Sendable {
    case edit([TypeEdit])
    /// The icon the owner's type shows; `nil` takes the owner's away and shows the author's again.
    case setIcon(String?)
    case make(NewType)
    /// `force` deletes a type that items, types or settings still name, and leaves them as they are.
    case delete(force: Bool)

    /// The part of the type it is for.
    var part: TypeChange {
        switch self {
        case .edit(let edits):
            switch edits.first {
            case .feedDays: .feed
            case .addField: .field
            default: .words
            }
        case .setIcon: .icon
        case .make: .create
        case .delete: .delete
        }
    }

    /// Whether the type the Marfa holds, or `nil` where it holds none, is as the request leaves it.
    ///
    /// Taking an icon away is never recognized, because nothing the page reads says which icon is the author's.
    func isMade(on type: ItemType?) -> Bool {
        switch (self, type) {
        case (.edit(let edits), let type?): edits.allSatisfy { $0.isMade(on: type) }
        case (.setIcon(let icon?), let type?): type.icon == icon
        case (.make(let new), let type?): new.isMade(as: type)
        case (.delete, nil): true
        default: false
        }
    }
}

/// The three texts of a type that the owner can change from the type's page.
struct TypeWords: Hashable, Sendable {
    var label: String
    var plural: String
    var description: String

    static var each: [WritableKeyPath<Self, String>] { [\.label, \.plural, \.description] }

    init(_ type: ItemType) {
        label = type.label ?? ""
        plural = type.plural
        description = type.description ?? ""
    }

    /// The words with the ones `edits` names changed.
    func with(_ edits: [TypeEdit]) -> Self {
        var words = self
        for edit in edits {
            switch edit {
            case .label(let text): words.label = text
            case .plural(let text): words.plural = text
            case .description(let text): words.description = text
            case .feedDays, .addField: break
            }
        }
        return words
    }
}

/// What the owner types about one type, kept until it is saved.
@dynamicMemberLookup
struct TypeTextDraft: Hashable, Sendable {
    /// The words as the owner has them now.
    private var words: TypeWords
    /// The words the Marfa held when the owner typed over them.
    private(set) var base: TypeWords
    /// The words a save sent, until the page knows whether the Marfa holds them.
    private(set) var sent: [TypeEdit] = []
    /// The words the Marfa holds once the ones sent are saved.
    private var landed: TypeWords { base.with(sent) }

    init(_ type: ItemType) {
        words = TypeWords(type)
        base = words
    }

    subscript(dynamicMember word: WritableKeyPath<TypeWords, String>) -> String {
        get { words[keyPath: word] }
        set { words[keyPath: word] = newValue }
    }

    var hasChanges: Bool { !unsaved.isEmpty }

    /// The texts that are not saved, or would not be once the words sent are.
    var unsaved: [String] { TypeWords.each.filter(isChanged).map { words[keyPath: $0] } }

    private func isChanged(_ word: KeyPath<TypeWords, String>) -> Bool {
        words[keyPath: word] != base[keyPath: word] || words[keyPath: word] != landed[keyPath: word]
    }

    /// The words the owner changed.
    var edits: [TypeEdit] {
        var edits: [TypeEdit] = []
        if words.label != base.label { edits.append(.label(words.label)) }
        if words.plural != base.plural { edits.append(.plural(words.plural)) }
        if words.description != base.description { edits.append(.description(words.description)) }
        return edits
    }

    /// Whether the Marfa now holds another text in a word the owner changed than the one they typed over.
    func isDisputed(by now: TypeWords) -> Bool {
        TypeWords.each.contains {
            isUnsaved($0, over: now) && ![base[keyPath: $0], landed[keyPath: $0]].contains(now[keyPath: $0])
        }
    }

    private func isUnsaved(_ word: KeyPath<TypeWords, String>, over now: TypeWords) -> Bool {
        isChanged(word) && words[keyPath: word] != now[keyPath: word]
    }

    /// Records that a save sends the words the owner changed.
    mutating func send() { sent = edits }

    /// Counts the words sent that `isSaved` as the ones the Marfa holds, and leaves what the owner has typed as it is.
    mutating func settle(_ isSaved: (TypeEdit) -> Bool) {
        base = base.with(sent.filter(isSaved))
        sent = []
    }

    /// Moves on to what the Marfa holds now, except in a word the owner changed.
    mutating func follow(_ now: TypeWords) {
        for word in TypeWords.each where !isUnsaved(word, over: now) {
            words[keyPath: word] = now[keyPath: word]
            base[keyPath: word] = now[keyPath: word]
        }
    }

    /// Moves on to what the Marfa holds now, with the words the owner changed typed over it.
    mutating func rebase(onto now: TypeWords) {
        follow(now)
        base = now
    }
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
}

/// Why what the owner asked for one type was not made.
struct TypeProblem: Sendable {
    let asked: TypeRequest
    let failure: OwnerFailure

    var change: TypeChange { asked.part }
}

/// The types of the Marfa: the list with counts and where each came from, one type's words, fields, icon and feed window,
/// and making and deleting a type.
///
/// - The page shows what the Marfa last answered about a type, whether to a read or to a change, so a read older than what the
///   page shows is dropped. The copy on this Mac can be minutes behind a change just made, so its types show only until the
///   Marfa has answered once.
/// - A change is sent for the revision the page showed when the change was asked for, which only the owner's own changes move
///   on. Words are sent only while the Marfa holds what the owner typed them over; when it holds another text in the same
///   word, the owner takes the current type (``useCurrent(_:)``) or keeps theirs on top of it (``keepMine(_:)``).
/// - A failed change counts as saved only after a read that succeeded and shows what was asked, because the Marfa can make a
///   change whose answer is then lost.
/// - Changes to one type are made one at a time, in the order they were asked for.
@MainActor @Observable
final class TypesModel: OwnerDraftHolding {
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var rows: [TypeRow] = []
    /// Why the last change to one type was not made, by the type.
    private(set) var problems: [String: TypeProblem] = [:]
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
    /// What the owner has typed in the Add Field row of each type's page, by the type's ID.
    ///
    /// The row shows while there is one. Only Add adds the field, and only Cancel drops what was typed.
    var newFields: [String: NewFieldDraft] = [:]

    private let context: OwnerContext
    private let source: any OwnerTypeSource
    private let itemCounts: (any OwnerCountSource)?
    private var slot = DraftSlot()
    /// The changes asked for and not finished, in the order they were asked for.
    private var turns: [Turn] = []
    /// The types a change is being sent for.
    private var sending: Set<String> = []
    private var readsBegun = 0
    /// The last read shown or, where a change has ended since, the last one begun before that: what the page shows is newer
    /// than what an earlier read answers.
    private var newestRead = 0
    /// Whether the Marfa has answered with a type, so the copy may be behind what the page shows.
    private var hasAnswered = false

    private struct Turn {
        let id: String
        let part: TypeChange
        /// The revision the page showed when the change was asked for, as the owner's own changes have moved it on since.
        var revision: String?
        let task: Task<OwnerFailure?, Never>
    }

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

    /// Reads the types again and shows them.
    func reload() async { _ = await read() }

    /// Reads the types again and shows them, and answers why the page does not show what the Marfa holds now, or `nil`.
    private func read() async -> OwnerFailure? {
        if rows.isEmpty { load = .loading }
        readsBegun += 1
        let number = readsBegun
        let types: [ItemType]
        let unread: OwnerFailure?
        switch await context.callAny({ _ in try await readTypes() }) {
        case .success(let read): (types, unread) = read
        case .failure where number <= newestRead: return await read()
        case .failure(let failure):
            load = load.after(failure)
            return failure
        }
        let everyCount = try? await itemCounts?.typeCounts(everyState: true)
        let listCount = try? await itemCounts?.typeCounts(everyState: false)
        guard number > newestRead, unread == nil || !hasAnswered else { return await read() }
        newestRead = number
        // A count read that fails keeps the counts last read, so a type that holds items is not taken for an empty one.
        if let everyCount { counts = everyCount }
        if let listCount { listedCounts = Self.familyCounts(listCount, types: types) }
        if unread == nil { settle(by: types) }
        show(types)
        load = .loaded
        return unread
    }

    /// The Marfa's types or, where it can't answer now and never has, the ones the copy holds with why.
    private func readTypes() async throws -> (types: [ItemType], unread: OwnerFailure?) {
        do {
            let types = try await source.itemTypes()
            hasAnswered = true
            return (types, nil)
        } catch let error as MarfaError where error.isTransient && !hasAnswered {
            guard let held = try? await source.heldItemTypes(), !held.isEmpty else { throw error }
            return (held, OwnerFailure(error))
        }
    }

    /// Settles what was not known to be saved by the types the Marfa answered a read with, and reports what the owner typed
    /// for a type that is gone.
    private func settle(by types: [ItemType]) {
        let held = Dictionary(types.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // Before a delete that turns out to be made is settled, which drops what was typed: the owner was told that it failed.
        for id in Set(drafts.keys).union(newFields.keys) where held[id] == nil && !isUnderWay(.delete, of: id) {
            report(id)
        }
        for (id, problem) in problems where problem.asked.isMade(on: held[id]) { settle(problem.asked, of: id) }
        for (id, type) in held where !sending.contains(id) { drafts[id]?.settle { $0.isMade(on: type) } }
    }

    /// Hands what the owner typed for a type to the app's report of text that is not kept, which shows it at once and lists it
    /// for a quit until it is read: no page shows a type that is gone.
    private func report(_ id: String) {
        let field = newFields.removeValue(forKey: id)
        let typed = (drafts.removeValue(forKey: id)?.unsaved ?? []) + [field?.name ?? "", field?.choices ?? ""]
        let text = typed.filter { !$0.isEmpty }.joined(separator: "\n")
        guard !text.isEmpty, let unsaved = context.unsaved else { return }
        let place = unsaved.register(Self.draftName) { .failed(reason: OwnerFailure.notFound.message) }
        unsaved.letGo(place, item: row(id)?.title ?? id, text: { text })
    }

    /// Puts `types` on the page, moves the drafts on to them and drops a draft with nothing left to save.
    private func show(_ types: [ItemType]) {
        let shown = types.filter { !Self.isHidden($0.id, ownVendor: ownVendor) }
        rows = shown.map { TypeRow(type: $0, group: Self.group(of: $0)) }.sorted {
            $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
        for type in shown { drafts[type.id]?.follow(TypeWords(type)) }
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

    /// Whether a quit or a sign-out has something to keep: a word the owner changed, or a new type or field they started.
    var hasUnsavedDraft: Bool {
        newType.isStarted || newFields.values.contains(where: \.isStarted)
            || drafts.values.contains(where: \.hasChanges)
    }

    private static let draftName = "Type words"

    func registerDrafts() { slot.register(Self.draftName, holder: self, in: context) }

    @discardableResult func unregisterDrafts() -> Task<Void, Never>? { slot.unregister(from: context) }

    /// Saves every changed word of every type, once the changes under way have ended.
    ///
    /// A draft the owner did not change is never saved, and no sign-in is offered while the app quits. A new type or field is
    /// never made here: making one needs the owner's Create or Add. One the owner has started is returned as a failure, so the
    /// quit lists it and the owner keeps the text.
    ///
    /// The drafts of a refused save stay as typed.
    func saveDraft() async -> OwnerFailure? {
        for turn in turns { _ = await turn.task.value }
        var failures: [OwnerFailure] = []
        if newType.isStarted { failures.append(.rejected(Words.typeCreateFirst.string)) }
        for id in newFields.keys.sorted() where newFields[id]?.isStarted == true {
            failures.append(.rejected(Words.typeAddFieldFirst(row(id)?.title ?? id)))
        }
        for id in drafts.keys.sorted() {
            if let failure = await saveWords(of: id, asking: false) { failures.append(failure) }
        }
        return failures.first
    }

    /// Makes the type the New Type sheet holds, when it is valid, and empties the sheet once it is made.
    ///
    /// An invalid one is not made and says why, and the sheet keeps what was typed.
    @discardableResult
    func makeNewType() async -> OwnerFailure? {
        guard newType.isStarted else { return nil }
        guard newType.isValid else { return .rejected(Words.typeNameRule.string) }
        return await make(newType.type)
    }

    /// Cancel in the New Type sheet: what was typed is dropped, unless the type is already being made.
    func cancelNewType() {
        if !isUnderWay(.create) { newType = NewTypeDraft() }
    }

    /// Adds the field typed in the type's Add Field row, and empties the row once it is added.
    @discardableResult
    func addNewField(to id: String) async -> OwnerFailure? {
        guard let draft = newFields[id], draft.isValid else { return nil }
        return await change(id, [.addField(draft.field)])
    }

    /// Cancel in the Add Field row: what was typed is dropped, unless the field is already being added.
    func cancelNewField(of id: String) {
        if !isUnderWay(.field, of: id) { newFields[id] = nil }
    }

    /// Saves the words the owner changed in the draft for `id`.
    ///
    /// A word the owner left alone is not sent, so a change another sign-in made to it stays. A save asked for while another
    /// is under way sends what that one left.
    @discardableResult
    func saveWords(of id: String) async -> OwnerFailure? { await saveWords(of: id, asking: true) }

    private func saveWords(of id: String, asking: Bool) async -> OwnerFailure? {
        // A word typed back to what it was is no change, and takes what the Marfa holds now.
        if let row = row(id) { drafts[id]?.follow(TypeWords(row.type)) }
        guard drafts[id]?.hasChanges == true else { return nil }
        return await inTurn(id, .words, asking: asking) { [self] in
            // Whether the Marfa holds the words sent last is not known, so neither is what these would be sent over.
            if drafts[id]?.sent.isEmpty == false, let failure = await read() { return failure }
            guard let draft = drafts[id], draft.hasChanges else { return nil }
            if isDisputed(id) { return .changed(version: nil, revision: row(id)?.type.revision) }
            drafts[id]?.send()
            return await perform(.edit(draft.edits), on: id)
        }
    }

    /// Whether another sign-in changed a word of the type that the owner is changing, so the owner is asked which to keep.
    func isDisputed(_ id: String) -> Bool {
        row(id).map { drafts[id]?.isDisputed(by: TypeWords($0.type)) == true } ?? false
    }

    /// Takes the Marfa's current type in place of the owner's draft.
    func useCurrent(_ id: String) {
        guard let row = row(id) else { return }
        drafts[id] = TypeTextDraft(row.type)
        problems[id] = nil
    }

    /// Keeps the owner's words on top of the Marfa's current type, so the next save can go through.
    ///
    /// A word the owner did not touch takes the current value, and a word they changed stays as typed.
    func keepMine(_ id: String) {
        guard let row = row(id) else { return }
        drafts[id]?.rebase(onto: TypeWords(row.type))
        problems[id] = nil
    }

    // MARK: Changing one type

    /// Makes `edits` to the type `id`, and answers why it was not saved, or `nil`.
    @discardableResult
    func change(_ id: String, _ edits: [TypeEdit]) async -> OwnerFailure? { await ask(.edit(edits), of: id) }

    /// Sets the icon the owner's type shows, or with `nil` removes the owner's and shows the author's again.
    @discardableResult
    func setIcon(_ icon: String?, of id: String) async -> OwnerFailure? { await ask(.setIcon(icon), of: id) }

    /// Makes a type of the owner's.
    ///
    /// The Marfa checks it first, and a refusal keeps what the owner typed.
    @discardableResult
    func make(_ new: NewType) async -> OwnerFailure? { await ask(.make(new), of: new.id) }

    /// Deletes a type no item, type or setting uses. `force` is for a type the Marfa says is in use, after the owner agreed to
    /// leave the items and settings naming it as they are.
    @discardableResult
    func delete(_ id: String, force: Bool = false) async -> OwnerFailure? { await ask(.delete(force: force), of: id) }

    /// Whether a change to one part of a type, or of any type with no `id`, is asked for and not finished.
    func isUnderWay(_ part: TypeChange, of id: String? = nil) -> Bool {
        turns.contains { $0.part == part && (id == nil || $0.id == id) }
    }

    private func ask(_ asked: TypeRequest, of id: String) async -> OwnerFailure? {
        await inTurn(id, asked.part) { [self] in await perform(asked, on: id) }
    }

    /// Runs a change to a type once the ones asked for before it are done, so no two are sent at the same revision.
    ///
    /// A quit waits for it from the moment it is asked for. The words are text, which a quit saves itself (``saveDraft()``).
    private func inTurn(
        _ id: String, _ part: TypeChange, asking: Bool = true, _ change: @escaping @MainActor () async -> OwnerFailure?
    ) async -> OwnerFailure? {
        let earlier = turns.last { $0.id == id }?.task
        let task = Task {
            _ = await earlier?.value
            let failure = await change()
            // The changes to one type end in the order they were asked for.
            if let index = turns.firstIndex(where: { $0.id == id }) { turns.remove(at: index) }
            return failure
        }
        turns.append(Turn(id: id, part: part, revision: row(id)?.type.revision, task: task))
        let work =
            part == .words
            ? nil
            : context.unsaved?.registerWork(Words.typeWork.string, outOfTime: Words.typeWorkOutOfTime.string) {
                await task.value.map { .failed(reason: $0.message) } ?? .kept
            }
        let failure = await task.value
        if let work { context.unsaved?.unregister(work) }
        if asking, let failure { await context.askForMore(failure) }
        return failure
    }

    /// Makes one change, and answers why it was not made, or `nil`.
    private func perform(_ asked: TypeRequest, on id: String) async -> OwnerFailure? {
        problems[id] = nil
        let held = row(id)?.type
        let result: Result<ItemType?, OwnerFailure>
        if let refusal = refusal(of: asked, on: id) {
            result = .failure(refusal)
        } else {
            sending.insert(id)
            result = await send(asked, to: id, holding: held)
            sending.remove(id)
            newestRead = readsBegun
        }
        switch result {
        case .success(let type):
            hasAnswered = true
            for index in turns.indices where turns[index].id == id && turns[index].revision == held?.revision {
                turns[index].revision = type?.revision
            }
            settle(asked, of: id)
            // Words are sent only over the ones the owner typed them over, so what else the answer changed, such as a
            // plural the Marfa makes from the label, is no other sign-in's.
            if asked.part == .words, let type { drafts[id]?.rebase(onto: TypeWords(type)) }
            show(rows.map(\.type).filter { $0.id != id } + (type.map { [$0] } ?? []))
            await reload()
            return nil
        case .failure(let failure):
            guard await read() == nil, asked.isMade(on: row(id)?.type) else {
                // The New Type sheet says itself why a type was not made.
                if asked.part != .create { problems[id] = TypeProblem(asked: asked, failure: failure) }
                return failure
            }
            settle(asked, of: id)
            return nil
        }
    }

    /// Records that the Marfa holds what was asked, so the text it was asked with is no longer unsaved.
    ///
    /// Text the owner has typed since stays.
    private func settle(_ asked: TypeRequest, of id: String) {
        problems[id] = nil
        switch asked {
        case .edit(let edits):
            if asked.part == .words { drafts[id]?.settle { _ in true } }
            if let draft = newFields[id], edits.contains(.addField(draft.field)) { newFields[id] = nil }
        case .setIcon: break
        case .make(let new):
            if newType.type == new { newType = NewTypeDraft() }
        case .delete:
            drafts[id] = nil
            newFields[id] = nil
        }
    }

    /// Why the change cannot be made at all, before anything is sent, or `nil`.
    private func refusal(of asked: TypeRequest, on id: String) -> OwnerFailure? {
        guard canChange else { return .notPermitted(InstancePermission.schemaWrite.rawValue) }
        if case .make(let new) = asked {
            return NewTypeDraft.isValidName(new.name) ? nil : .rejected(Words.typeNameRule.string)
        }
        guard let held = row(id) else { return .notFound }
        guard held.group == .yours || held.group == .fromApps else { return .failed(fixedLine(of: held) ?? "") }
        // Words are held to the ones they were typed over instead.
        if asked.part != .words, turns.first(where: { $0.id == id })?.revision != held.type.revision {
            return .changed(version: nil, revision: held.type.revision)
        }
        // The definition does not name the fields the type inherits.
        if case .edit(let edits) = asked {
            for case .addField(let field) in edits where held.type.fields.contains(where: { $0.name == field.name }) {
                return .rejected(Words.typeChangeFailed.string)
            }
        }
        return nil
    }

    /// Sends one change, and answers the type as the Marfa then holds it: `nil` once it is deleted.
    private func send(
        _ asked: TypeRequest, to id: String, holding held: ItemType?
    ) async -> Result<ItemType?, OwnerFailure> {
        let instance = context.instanceID
        return await context.callAny { server in
            let client = Client(server)
            // The type to change, which must be the one the page shows. The Marfa's own check is not enough: an icon call names
            // no revision, and a type changed back to what it was has the revision it had.
            func shown(at revision: String?) throws -> ItemType {
                guard let held, revision == held.revision else {
                    throw MarfaError.versionConflict(message: "the type changed since the page read it", server: nil)
                }
                return held
            }
            switch asked {
            case .edit(let edits):
                var definition = try await server.definition(ofItemType: id)
                let held = try shown(at: definition["revision"]?.string)
                for edit in edits { Self.apply(edit, to: &definition) }
                let answer = try await server.replace(itemType: id, with: definition, expecting: instance)
                return Self.type(held, with: edits, icon: held.icon, answered: answer)
            case .setIcon(let icon):
                let before = try await client.getType(path: .init(id: id)).ok.body.json
                let held = try shown(at: before.value2.revision)
                let set = try await server.setTypeIcon(icon, ofType: id, expecting: instance)
                // The call answers only the icon. The revision it leaves also names what another sign-in changed meanwhile,
                // in the type or in one it takes from, so it is taken only where the page shows all it names.
                if let now = try? await client.getType(path: .init(id: id)).ok.body.json,
                    Self.differOnlyInIcon(before, now)
                {
                    return Self.type(held, icon: now.value1.displayHints?.icon, answered: now)
                }
                return Self.type(held, icon: set, answered: before)
            case .make(let new):
                let definition = try Self.definition(of: new)
                _ = try await client.check(itemType: definition)
                let answer = try await client.register(itemType: definition)
                let made = ItemType(id: id, parent: new.parent, origin: .registered)
                return Self.type(made, icon: new.icon, answered: answer)
            case .delete(let force):
                try await client.delete(itemType: id, force: force, revision: held?.revision)
                return nil
            }
        }
    }
}
