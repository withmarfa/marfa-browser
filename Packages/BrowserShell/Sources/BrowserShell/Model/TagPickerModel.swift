import BrowserCore
import BrowserDesign
import Foundation
import Observation

/// The items the Add Tag sheet's tag picker changes.
struct TagSheetTarget: Identifiable, Hashable {
    let id = UUID()
    let ids: [String]
}

/// What became of adding a tag to the picker's items or taking it off.
struct TagChange {
    /// The items that took the change.
    var kept: [String]
    /// Why some or all of the items did not, in words, or `nil` where all did.
    var problem: String?
}

/// What the tag picker offers for one item or several, and what choosing a row does.
///
/// It searches the tags in use, as the copy counts them, offering those that start with what was typed, so nothing
/// reads a list of items. The favourite tag is left out: the star owns it. For several items, a tag some of them carry
/// is marked as such, and choosing it gives it to all of them.
///
/// What is typed is a search, not Marfa data: a picker that goes, with its popover, sheet or window, keeps nothing of
/// it. A tag is added or taken off only when the person chooses a row, such as Add as New Tag. While that write is under
/// way the picker registers it with ``UnsavedText``, so a quit or a sign-out waits for it and a picker that goes reports
/// it if it fails. The write is sent once: every flush waits for the same one.
@MainActor
@Observable
final class TagPickerModel {
    /// How many tags are offered before the person asks for all of them.
    static let shownAtFirst = 8
    static let showAllID = "tag-picker.show-all"
    static let newID = "tag-picker.new"

    var query = "" {
        didSet { if query != oldValue { highlight = nil } }
    }
    /// Why the last change was not kept, in words.
    private(set) var problem: String?
    private(set) var showsAll = false
    /// The items that carry each tag.
    private var carriers: [String: Set<String>]
    /// The items the picker tags.
    private let ids: [String]
    private var use: [TagUse]
    private var highlight: String?
    @ObservationIgnored private let setTag: @MainActor (String, Bool) async -> TagChange
    @ObservationIgnored private let unsaved: UnsavedText
    /// The tag writes under way, each with the tag's name and its place in ``UnsavedText``.
    @ObservationIgnored private var writing: [UUID: (name: String, registration: UnsavedText.Registration)] = [:]

    /// A picker for one item.
    ///
    /// - Parameters:
    ///   - have: The tags the item carries.
    ///   - use: The tags in use in the Marfa, with how many items carry each.
    ///   - setTag: Adds a tag to the item (`true`) or takes it off (`false`). It answers `nil` when that worked, or the
    ///     reason in words when it did not.
    convenience init(
        itemID: String, have: [String], use: [TagUse], unsaved: UnsavedText,
        setTag: @escaping @MainActor (String, Bool) async -> String?
    ) {
        self.init(
            ids: [itemID], carriers: Dictionary(have.map { ($0, [itemID]) }, uniquingKeysWith: { a, _ in a }), use: use,
            unsaved: unsaved,
            setTag: { tag, on in
                let reason = await setTag(tag, on)
                return TagChange(kept: reason == nil ? [itemID] : [], problem: reason)
            })
    }

    /// A picker for the items `ids`, of which `carriers` says which carry each tag; `setTag` changes all of them.
    init(
        ids: [String], carriers: [String: Set<String>], use: [TagUse], unsaved: UnsavedText,
        setTag: @escaping @MainActor (String, Bool) async -> TagChange
    ) {
        self.ids = ids
        let known = Set(ids)
        self.carriers = carriers.mapValues { $0.intersection(known) }.filter { !$0.value.isEmpty }
        self.use = use
        self.unsaved = unsaved
        self.setTag = setTag
    }

    /// How many items the picker tags.
    private var total: Int { max(ids.count, 1) }

    /// The tags every item carries now.
    var have: Set<String> { Set(carriers.filter { $0.value.count >= total }.keys) }

    /// The name the person typed, without the spaces around it.
    var typedName: String { TagName.cleaned(query) }

    /// Why what was typed is offered as no new tag, or `nil` where it is or nothing was typed.
    var nameProblem: String? {
        let name = typedName
        guard !name.isEmpty, !ordered.contains(where: { $0.name == name }), let problem = TagName.problem(with: name)
        else { return nil }
        return Words.tagProblem(problem)
    }

    /// The rows to draw, in order: tags the item has, then the most used, then Show All Tags, then the new tag.
    var rows: [TagPickerRow] {
        let name = typedName
        var matches = ordered.filter { matches($0.name, name) }
        let isCut = name.isEmpty && !showsAll && matches.count > Self.shownAtFirst
        if isCut { matches = Array(matches.prefix(Self.shownAtFirst)) }
        var rows = matches.map { tag in
            TagPickerRow(id: tag.name, kind: .tag(name: tag.name, count: tag.count, mark: mark(of: tag.name)))
        }
        if isCut { rows.append(TagPickerRow(id: Self.showAllID, kind: .showAll)) }
        if canCreate(name) { rows.append(TagPickerRow(id: Self.newID, kind: .new(name: name))) }
        return rows
    }

    /// The ID of the row that Return chooses.
    ///
    /// It is the one the arrows moved to; else, once something is typed, the first tag not yet on every item, else the
    /// new tag. With nothing typed, no row is chosen until an arrow moves to one.
    var highlighted: String? {
        let rows = rows
        if let highlight, rows.contains(where: { $0.id == highlight }) { return highlight }
        guard !typedName.isEmpty else { return nil }
        let first = rows.first { row in
            if case .tag(_, _, let mark) = row.kind { return mark != .on }
            return false
        }
        return (first ?? rows.first { $0.id == Self.newID })?.id
    }

    func move(_ step: Int) {
        let ids = rows.map(\.id)
        guard !ids.isEmpty else { return }
        let now = highlighted.flatMap { ids.firstIndex(of: $0) } ?? (step > 0 ? -1 : ids.count)
        highlight = ids[min(max(now + step, 0), ids.count - 1)]
    }

    /// Chooses a row: a tag every item has is taken off, any other is given to all of them, the new tag is made and
    /// added.
    func choose(_ row: TagPickerRow) async {
        switch row.kind {
        case .showAll:
            showsAll = true
        case .new(let name):
            if await set(name, on: true) { query = "" }
        case .tag(let name, _, let mark):
            await set(name, on: mark != .on)
        }
    }

    /// Return: chooses the highlighted row; with nothing typed and no row moved to, it runs `finish`, as Done does.
    func returnKey(finish: @MainActor () -> Void) async {
        guard let id = highlighted, let row = rows.first(where: { $0.id == id }) else {
            if typedName.isEmpty { finish() }
            return
        }
        await choose(row)
    }

    /// Takes in the tags in use after they were read again, and the tags the one item carries.
    func update(use: [TagUse], have: [String]) {
        self.use = use
        let all = Set(ids)
        carriers = Dictionary(have.map { ($0, all) }, uniquingKeysWith: { a, _ in a })
    }

    /// Takes in the tags in use after they were read again.
    func update(use: [TagUse]) {
        self.use = use
    }

    /// The picker went: what was typed goes with it, and a tag write under way is let go, so a failure is reported
    /// with the tag's name and stays on the list.
    @discardableResult
    func disappear() -> Task<Void, Never>? {
        guard !writing.isEmpty else { return nil }
        let going = writing.values
        writing = [:]
        let tasks = going.map { write in unsaved.letGo(write.registration, text: { write.name }) }
        return Task {
            for task in tasks { await task.value }
        }
    }

    /// Adds the tag or takes it off, registered with ``UnsavedText`` until the answer comes.
    @discardableResult
    private func set(_ name: String, on: Bool) async -> Bool {
        problem = nil
        let task = Task { await setTag(name, on) }
        let id = UUID()
        let registration = unsaved.register(on ? Words.addingTag(name) : Words.removingTag(name)) {
            Self.outcome(await task.value)
        }
        writing[id] = (name, registration)
        let change = await task.value
        // A picker that went let the write go, and the list keeps it until it is kept or the person reads its report.
        if writing.removeValue(forKey: id) != nil { unsaved.unregister(registration) }
        return take(change, of: name, on: on)
    }

    /// What a tag write did, for a quit or a picker that went: any item that did not take it is a failure.
    private static func outcome(_ change: TagChange) -> FlushOutcome {
        if let problem = change.problem { return .failed(reason: problem) }
        return change.kept.isEmpty ? .failed(reason: Words.tagNotChanged.string) : .kept
    }

    /// Takes in what became of a change, marking the tag on the items that took it; `false` where none did.
    private func take(_ change: TagChange, of name: String, on: Bool) -> Bool {
        guard !change.kept.isEmpty else {
            problem = change.problem.map(Words.notAccepted)
            return false
        }
        problem = change.problem
        let before = carriers[name] ?? []
        let kept = Set(change.kept)
        let after = on ? before.union(kept) : before.subtracting(kept)
        carriers[name] = after.isEmpty ? nil : after
        let moved = after.count - before.count
        if let index = use.firstIndex(where: { $0.name == name }) {
            use[index].count = use[index].count.map { max($0 + moved, 0) }
        } else if on {
            use.append(TagUse(name: name, count: moved))
        }
        return true
    }

    private func mark(of name: String) -> TagMark {
        let count = carriers[name]?.count ?? 0
        return count >= total ? .on : count > 0 ? .some : .off
    }

    /// The tags the items carry first, then the most used by count and name; the favourite tag is never listed.
    private var ordered: [TagUse] {
        var all = use.filter { $0.name != ItemDetail.favouriteTag }
        let known = Set(all.map(\.name))
        all += Set(carriers.keys).subtracting(known).filter { $0 != ItemDetail.favouriteTag }
            .map { TagUse(name: $0, count: nil) }
        return all.sorted { a, b in
            let aHas = carriers[a.name] != nil
            let bHas = carriers[b.name] != nil
            if aHas != bHas { return aHas }
            if (a.count ?? 0) != (b.count ?? 0) { return (a.count ?? 0) > (b.count ?? 0) }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    private func matches(_ tag: String, _ name: String) -> Bool {
        name.isEmpty || tag.range(of: name, options: [.caseInsensitive, .diacriticInsensitive, .anchored]) != nil
    }

    private func canCreate(_ name: String) -> Bool {
        !name.isEmpty && TagName.problem(with: name) == nil && !ordered.contains { $0.name == name }
    }
}
