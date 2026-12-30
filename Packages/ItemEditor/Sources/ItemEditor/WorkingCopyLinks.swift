import Foundation
import Marfa

/// Answers the editor's questions about links from a working copy alone, with no request to the Marfa.
///
/// The core says which item a link names (`linkCandidates`), so this never guesses: a name two items answer to is a
/// choice, and a name none answers to is missing. The links of one request are one question to the core, however many
/// there are. Title suggestions come from the copy's search, a page at a time, never
/// from a read of every item.
public struct WorkingCopyLinks: ItemLinkSource {
    private let copy: WorkingCopy
    private let suggestionLimit: Int

    public init(copy: WorkingCopy, suggestionLimit: Int = 12) {
        self.copy = copy
        self.suggestionLimit = suggestionLimit
    }

    public func titles(matching query: String, in itemID: String) async -> [String] {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            let hits = try? await copy.search(query, limit: suggestionLimit * 3).rows
        else { return [] }
        var seen = Set<String>()
        let named = hits.compactMap { hit -> (id: String, title: String)? in
            guard hit.item.id != itemID, hit.row == nil, let title = hit.item.title,
                Self.spells(title), seen.insert(title).inserted
            else { return nil }
            return (hit.item.id, title)
        }
        guard !named.isEmpty,
            let answers = try? await copy.items.linkCandidates(of: named.map(\.title), in: itemID),
            answers.count == named.count
        else { return [] }
        return zip(named, answers)
            .filter { Self.offers($1, item: $0.id) }
            .prefix(suggestionLimit)
            .map(\.0.title)
    }

    public func answers(for links: [AuthoredLink], in itemID: String) async -> [LinkAnswer] {
        // The core reads each link where it stands, since inside a table cell `[[Plan\|Label]]` names `Plan`, and
        // outside one the backslash is text. What the page made of the target is not used.
        var parsed: [String: [LinkParts]] = [:]
        let read = links.map { link -> LinkParts? in
            let parts = parsed[link.context] ?? linkParts(in: link.context)
            parsed[link.context] = parts
            return parts.first { $0.text == link.raw }
        }
        let asked = Array(Set(read.compactMap(\.?.target)))
        guard !asked.isEmpty,
            let candidates = try? await copy.items.linkCandidates(of: asked, in: itemID),
            candidates.count == asked.count
        else {
            // The core binds an ID to no other item, so a link by ID is answered while the copy downloads everything
            // again, when the core refuses to say what a link names.
            var answers: [LinkAnswer] = []
            for link in read {
                var item: LinkedItem?
                if let id = link?.name.text, ItemID.isValid(id) { item = await linkedItem(id) }
                answers.append(item.map { .item($0) } ?? .choices([]))
            }
            return answers
        }
        let byTarget = Dictionary(zip(asked, candidates), uniquingKeysWith: { first, _ in first })
        var held: [String: LinkedItem?] = [:]
        var answers: [LinkAnswer] = []
        for link in read {
            guard let link, let answer = byTarget[link.target] else {
                answers.append(.choices([]))
                continue
            }
            let ids = answer.state == .bound ? (answer.item.map { [$0] } ?? answer.candidates) : answer.candidates
            guard !ids.isEmpty else {
                answers.append(answer.state == .unresolved ? .missing : .choices([]))
                continue
            }
            var items: [LinkedItem] = []
            for id in ids {
                if held[id] == nil { held[id] = .some(await linkedItem(id)) }
                if let item = held[id] ?? nil { items.append(item) }
            }
            switch items.count {
            case 0: answers.append(.missing)
            case 1: answers.append(.item(items[0]))
            default: answers.append(.choices(items))
            }
        }
        return answers
    }

    /// The item `id`, unless it is in the Bin or the copy cannot read it.
    private func linkedItem(_ id: String) async -> LinkedItem? {
        guard let item = try? await copy.items.get(id), item.trashedAt == nil else { return nil }
        return LinkedItem(id: id, title: item.title ?? "")
    }

    /// Whether `[[title]]` is one link the core reads with exactly that name, so a suggestion survives as written.
    static func spells(_ title: String) -> Bool {
        let text = "[[\(title)]]"
        let parts = linkParts(in: text)
        guard parts.count == 1, let link = parts.first, link.text == text else { return false }
        return link.name.text == title && link.heading == nil && link.alias == nil
    }

    /// Whether the core binds `[[title]]` to the item `item`, or leaves it with that item the only one held.
    static func offers(_ answer: LinkCandidates, item: String) -> Bool {
        switch answer.state {
        case .bound: answer.item == item
        case .unresolved: answer.candidates == [item]
        case .ambiguous: false
        }
    }
}
