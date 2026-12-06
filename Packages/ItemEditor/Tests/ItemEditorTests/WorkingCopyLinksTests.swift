import Foundation
import Marfa
import MarfaTesting
import Testing

@testable import ItemEditor

struct WorkingCopyLinksTests {
    private static let note = ItemType(
        id: "core.note", label: "Note",
        fields: [
            TypeField(name: "title", type: "string", declaredBy: "core.note"),
            TypeField(name: "body", type: "string", declaredBy: "core.note"),
        ], titleField: "title", bodyField: "body")

    private static func item(_ id: String, _ title: String, body: String = "") -> Item {
        Item(
            id: id, type: "core.note", properties: ["title": .string(title), "body": .string(body)], state: .active,
            tier: .library, version: 1, schemaVersion: 1, source: "marfa", sourceId: nil,
            occurredAt: "2026-01-02T03:04:05Z", createdAt: "2026-01-02T03:04:05Z", updatedAt: "2026-01-03T03:04:05Z",
            tags: [], title: title, body: body, unreadableProperties: nil)
    }

    /// A copy whose core binds a name to the item of that title, and leaves two items of one title ambiguous.
    private static func links(_ items: [Item], asked: Asked = Asked()) -> WorkingCopyLinks {
        let fake = WorkingCopy.fake(
            items: items, itemTypes: [note],
            linkCandidates: { target, _ in
                asked.record(target)
                // The core takes a name and an alias together, as `Plan|Label`, and names the item by the name.
                let name = target.split(separator: "|", maxSplits: 1).first.map(String.init) ?? target
                let named = items.filter { $0.title == name }
                switch named.count {
                case 0: return LinkCandidates(target: target, state: .unresolved, item: nil, candidates: [])
                case 1:
                    return LinkCandidates(target: target, state: .bound, item: named[0].id, candidates: [named[0].id])
                default:
                    return LinkCandidates(target: target, state: .ambiguous, item: nil, candidates: named.map(\.id))
                }
            })
        return WorkingCopyLinks(copy: fake.copy)
    }

    final class Asked: @unchecked Sendable {
        private let lock = NSLock()
        private var targets: [String] = []
        func record(_ target: String) { lock.withLock { targets.append(target) } }
        var all: [String] { lock.withLock { targets } }
    }

    @Test func aLinkInATableCellNamesTheItemBeforeTheEscapedBar() async {
        let asked = Asked()
        let links = Self.links([Self.item("plan", "Plan"), Self.item("a", "Notes")], asked: asked)
        let body = "Intro\n\n| Name | Link |\n| --- | --- |\n| Roadmap | [[Plan\\|Label]] |\n\nAfter"

        let answer = await links.answer(
            for: AuthoredLink(page: PageLink(page: ["raw": "[[Plan\\|Label]]", "target": "Plan"])!, in: body), in: "a")

        #expect(answer == .item(LinkedItem(id: "plan", title: "Plan")))
        #expect(asked.all == ["Plan|Label"], "The core reads the link in its table, where \\| is the bar.")
    }

    @Test func theSameTextOutsideATableCellNamesAnItemWithABackslashInItsName() async {
        let asked = Asked()
        let links = Self.links([Self.item("plan", "Plan"), Self.item("a", "Notes")], asked: asked)

        let answer = await links.answer(for: AuthoredLink(raw: "[[Plan\\|Label]]", target: "Plan\\"), in: "a")

        #expect(answer == .missing)
        #expect(asked.all == ["Plan\\|Label"], "Outside a table a backslash is text, as the core reads it.")
    }

    @Test func aLinkIsFoundInTheTableRowOfTheBodyThatHoldsIt() {
        let body = "[[Plan\\|Label]] outside\n\n| a | b |\n| - | - |\n| x | [[Plan\\|Label]] |\n\n[[Other]]"
        let link = AuthoredLink(page: PageLink(page: ["raw": "[[Plan\\|Label]]", "target": "Plan"])!, in: body)
        #expect(
            link.context == "| a | b |\n| - | - |\n| x | [[Plan\\|Label]] |", "A link in a table is read in its table.")
        let outside = AuthoredLink(page: PageLink(page: ["raw": "[[Other]]", "target": "Other"])!, in: body)
        #expect(outside.context == "[[Other]]")
        let unknown = AuthoredLink(page: PageLink(page: ["raw": "[[New]]", "target": "New"])!, in: body)
        #expect(unknown.context == "[[New]]")
    }

    @Test func aLinkToANameNoItemHasIsMissing() async {
        let links = Self.links([Self.item("a", "Notes")])
        let answer = await links.answer(for: AuthoredLink(raw: "[[Nowhere]]", target: "Nowhere"), in: "a")
        #expect(answer == .missing)
    }

    @Test func aNameTwoItemsHaveIsAChoiceNeverAGuess() async {
        let links = Self.links([Self.item("one", "Plan"), Self.item("two", "Plan"), Self.item("a", "Notes")])
        let answer = await links.answer(for: AuthoredLink(raw: "[[Plan]]", target: "Plan"), in: "a")
        #expect(answer == .choices([LinkedItem(id: "one", title: "Plan"), LinkedItem(id: "two", title: "Plan")]))
    }

    @Test func titlesOfferedAfterTheBracketsLeaveOutTheItemItselfAndNamesTheCoreWouldNotBind() async {
        let links = Self.links([
            Self.item("a", "Planning notes"), Self.item("b", "Plan"), Self.item("c", "Plan B"),
            Self.item("d", "Plan"), Self.item("e", "Plan ]] odd"),
        ])

        let titles = await links.titles(matching: "Plan", in: "a")

        #expect(titles.contains("Plan B"))
        #expect(!titles.contains("Planning notes"), "The item being edited is not offered to itself.")
        #expect(!titles.contains("Plan"), "Two items named Plan make the name ambiguous, so it is not offered.")
        #expect(!titles.contains("Plan ]] odd"), "A title that would end the link early is not offered.")
    }

    @Test func nothingIsOfferedForNothingTyped() async {
        let links = Self.links([Self.item("a", "Notes")])
        #expect(await links.titles(matching: "  ", in: "a").isEmpty)
    }
}
