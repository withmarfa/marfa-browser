import Foundation
import Marfa

/// Answers the editor's questions about links from a working copy alone, with no request to the Marfa.
///
/// The core says which item a link names (`linkCandidates`), so this never guesses: a name two items answer to is a
/// choice, and a name none answers to is missing. Title suggestions come from the copy's search, a page at a time, never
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

    public func answer(for link: AuthoredLink, in itemID: String) async -> LinkAnswer {
        // The core reads the link's authored text again: what the page decoded of it is not used, since the page reads
        // a backslash as an escape and Marfa does not.
        let parts = linkParts(in: link.raw)
        guard parts.count == 1, let part = parts.first, part.text == link.raw,
            let answers = try? await copy.items.linkCandidates(of: [part.target], in: itemID),
            let answer = answers.first
        else { return .choices([]) }
        let ids =
            answer.state == .bound
            ? (answer.item.map { [$0] } ?? answer.candidates) : answer.candidates
        guard !ids.isEmpty else { return answer.state == .unresolved ? .missing : .choices([]) }
        var items: [LinkedItem] = []
        for id in ids {
            guard let held = try? await copy.items.get(id), held.trashedAt == nil else { continue }
            items.append(LinkedItem(id: id, title: held.title ?? ""))
        }
        switch items.count {
        case 0: return .missing
        case 1: return .item(items[0])
        default: return .choices(items)
        }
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
