import BrowserCore
import BrowserDesign
import Foundation
import Observation

/// The items the Add Tag sheet's tag picker changes.
struct TagSheetTarget: Identifiable, Hashable {
    let id = UUID()
    let ids: [String]
}

/// What the tag picker offers for one item or several, and what choosing a row does.
///
/// It searches the tags in use, as the copy counts them, offering those that start with what was typed, so nothing
/// reads a list of items. The favourite tag is left out: the star owns it. For several items, a tag some of them carry
/// is marked as such, and choosing it gives it to all of them.
@MainActor
@Observable
final class TagPickerModel {
    /// How many tags are offered before the person asks for all of them.
    static let shownAtFirst = 8
    static let showAllID = "tag-picker.show-all"
    static let newID = "tag-picker.new"

    var query = "" {
        didSet {
            if query != oldValue { highlight = nil }
        }
    }
    /// Why the last change was not kept, in words.
    private(set) var problem: String?
    private(set) var showsAll = false
    /// How many of the items carry each tag.
    private var carriers: [String: Int]
    /// How many items the picker tags.
    private let total: Int
    private var use: [TagUse]
    private var highlight: String?
    @ObservationIgnored private let setTag: @MainActor (String, Bool) async -> String?

    /// A picker for one item.
    ///
    /// - Parameters:
    ///   - have: The tags the item carries.
    ///   - use: The tags in use in the Marfa, with how many items carry each.
    ///   - setTag: Adds a tag to the item (`true`) or takes it off (`false`). It answers `nil` when that worked, or the
    ///     reason in words when it did not.
    convenience init(have: [String], use: [TagUse], setTag: @escaping @MainActor (String, Bool) async -> String?) {
        self.init(
            carriers: Dictionary(have.map { ($0, 1) }, uniquingKeysWith: { a, _ in a }), of: 1, use: use, setTag: setTag
        )
    }

    /// A picker for `total` items, of which `carriers` says how many carry each tag; `setTag` changes all of them.
    init(
        carriers: [String: Int], of total: Int, use: [TagUse],
        setTag: @escaping @MainActor (String, Bool) async -> String?
    ) {
        self.carriers = carriers.filter { $0.value > 0 }
        self.total = max(total, 1)
        self.use = use
        self.setTag = setTag
    }

    /// The tags every item carries now.
    var have: Set<String> { Set(carriers.filter { $0.value >= total }.keys) }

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

    /// The ID of the row that Return chooses: the one the arrows moved to, else the first tag not yet on every item,
    /// else the new tag.
    var highlighted: String? {
        let rows = rows
        if let highlight, rows.contains(where: { $0.id == highlight }) { return highlight }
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

    /// Return: chooses the highlighted row.
    func returnKey() async {
        guard let id = highlighted, let row = rows.first(where: { $0.id == id }) else { return }
        await choose(row)
    }

    /// Takes in the tags in use after they were read again, and the tags the one item carries.
    func update(use: [TagUse], have: [String]) {
        self.use = use
        carriers = Dictionary(have.map { ($0, total) }, uniquingKeysWith: { a, _ in a })
    }

    /// Takes in the tags in use after they were read again.
    func update(use: [TagUse]) {
        self.use = use
    }

    @discardableResult
    private func set(_ name: String, on: Bool) async -> Bool {
        problem = nil
        if let reason = await setTag(name, on) {
            problem = Words.notAccepted(reason)
            return false
        }
        let before = carriers[name] ?? 0
        let change = on ? total - before : -before
        carriers[name] = on ? total : nil
        if let index = use.firstIndex(where: { $0.name == name }) {
            use[index].count = use[index].count.map { max($0 + change, 0) }
        } else if on {
            use.append(TagUse(name: name, count: change))
        }
        return true
    }

    private func mark(of name: String) -> TagMark {
        let count = carriers[name] ?? 0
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
