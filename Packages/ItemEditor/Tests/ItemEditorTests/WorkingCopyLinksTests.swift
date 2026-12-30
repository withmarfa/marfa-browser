import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import TestSupport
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
        let byTitle = Dictionary(grouping: items) { $0.title ?? "" }
        let fake = WorkingCopy.fake(
            items: items, itemTypes: [note],
            linkCandidates: { target, _ in
                asked.record(target)
                // The core takes a name and an alias together, as `Plan|Label`, and names the item by the name.
                let name = target.split(separator: "|", maxSplits: 1).first.map(String.init) ?? target
                let named = byTitle[name] ?? []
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

        let link = AuthoredLink.contexts(of: [PageLink(raw: "[[Plan\\|Label]]", target: "Plan")], in: body)[0]
        let answer = await links.answer(for: link, in: "a")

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
        let links = AuthoredLink.contexts(
            of: [
                PageLink(raw: "[[Plan\\|Label]]", target: "Plan"), PageLink(raw: "[[Other]]", target: "Other"),
                PageLink(raw: "[[New]]", target: "New"),
            ], in: body)
        #expect(
            links[0].context == "| a | b |\n| - | - |\n| x | [[Plan\\|Label]] |",
            "A link in a table is read in its table.")
        #expect(links[1].context == "[[Other]]")
        #expect(links[2].context == "[[New]]")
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

    /// The fake's core refuses every question about links here, as the core does while the copy downloads everything
    /// again.
    @MainActor
    @Test func aLinkByIDOpensWhileTheCopyRefusesItsLinksAndAnotherSaysItCannot() async throws {
        let id = ItemID.make()
        let absent = ItemID.make()
        let fake = WorkingCopy.fake(items: [Self.item(id, "Plan"), Self.item("a", "Notes")], itemTypes: [Self.note])
        let scratch = Scratch()
        defer { scratch.remove() }
        let navigation = NavigationHub()
        let model = EditorModel(
            folder: try #require(ItemEditor.pageFolder),
            document: FakeDocument(ItemText(id: "a", title: "Notes", body: "", version: 1)),
            unsavedText: UnsavedText(), links: WorkingCopyLinks(copy: fake.copy), navigation: navigation,
            rescue: scratch.rescue, preferences: try untouchedPreferences())

        for name in ["Plan", absent] {
            await model.follow(AuthoredLink(raw: "[[\(name)]]", target: name), in: "a")
            #expect(model.linkNote == Words.linkCantOpen.string)
            #expect(navigation.takeOpenRequest() == nil)
        }

        await model.follow(AuthoredLink(raw: "[[\(id)|Label]]", target: id), in: "a")
        #expect(model.linkNote == nil)
        #expect(navigation.takeOpenRequest()?.itemID == id)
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

    // MARK: Many links at once

    @Test func eachLinkOfARequestIsReadWhereItStands() {
        let body = "[[A]] first\n\nThen [[B]] and [[A]]\n\n| x |\n| - |\n| [[C\\|Label]] |\n| [[D]] |\n\nLast [[D]]"
        let asked = [
            PageLink(raw: "[[A]]", target: "A"), PageLink(raw: "[[B]]", target: "B"),
            PageLink(raw: "[[C\\|Label]]", target: "C"), PageLink(raw: "[[D]]", target: "D"),
            PageLink(raw: "[[Gone]]", target: "Gone"),
        ]

        let links = AuthoredLink.contexts(of: asked, in: body)

        #expect(
            links.map(\.context) == [
                "[[A]] first", "Then [[B]] and [[A]]", "| x |\n| - |\n| [[C\\|Label]] |\n| [[D]] |",
                "| x |\n| - |\n| [[C\\|Label]] |\n| [[D]] |", "[[Gone]]",
            ])
        #expect(links.map(\.raw) == asked.map(\.raw))
    }

    @Test func theLinksOfARequestAreAnsweredInTheOrderAsked() async {
        let links = Self.links([Self.item("plan", "Plan"), Self.item("one", "Two"), Self.item("two", "Two")])
        let body = "[[Plan]] and [[Nowhere]]\n\n| a |\n| - |\n| [[Plan\\|Label]] |\n\n[[Two]]"
        let asked = AuthoredLink.contexts(
            of: [
                PageLink(raw: "[[Plan]]", target: "Plan"), PageLink(raw: "[[Nowhere]]", target: "Nowhere"),
                PageLink(raw: "[[Plan\\|Label]]", target: "Plan"), PageLink(raw: "[[Two]]", target: "Two"),
            ], in: body)

        let answers = await links.answers(for: asked, in: "plan")

        let plan = LinkedItem(id: "plan", title: "Plan")
        #expect(
            answers == [
                .item(plan), .missing, .item(plan),
                .choices([LinkedItem(id: "one", title: "Two"), LinkedItem(id: "two", title: "Two")]),
            ])
    }

    /// A body of 1,000,000 characters with thousands of distinct links, half of which name an item.
    private static func millionCharacterBody() -> (body: String, asked: [PageLink], items: [Item]) {
        var body = ""
        var asked: [PageLink] = []
        var items: [Item] = [Self.item("self", "This item")]
        var n = 0
        while true {
            n += 1
            var block =
                "Paragraph \(n) is about [[Topic \(n)]], written out at some length so it reads like a note.\n\n"
            if n.isMultiple(of: 10) { block += "| Name | Link |\n| --- | --- |\n| Row | [[Table \(n)\\|Label]] |\n\n" }
            guard body.utf8.count + block.utf8.count < 1_000_000 else { break }
            body += block
            asked.append(PageLink(raw: "[[Topic \(n)]]", target: "Topic \(n)"))
            if n.isMultiple(of: 10) { asked.append(PageLink(raw: "[[Table \(n)\\|Label]]", target: "Table \(n)")) }
            if n.isMultiple(of: 2) { items.append(Self.item("topic-\(n)", "Topic \(n)")) }
        }
        body += String(repeating: "x", count: 1_000_000 - body.count)
        return (body, asked, items)
    }

    /// A source that says when the editor's question reaches it, and whether it came on the main thread.
    final class Reached: ItemLinkSource, @unchecked Sendable {
        private let lock = NSLock()
        private var reached = false
        private var onMainThread = false
        var hasBeenReached: Bool { lock.withLock { reached } }
        var askedOnTheMainThread: Bool { lock.withLock { onMainThread } }
        func titles(matching query: String, in itemID: String) async -> [String] { [] }
        func answers(for links: [AuthoredLink], in itemID: String) async -> [LinkAnswer] {
            let main = pthread_main_np() != 0
            lock.withLock {
                reached = true
                onMainThread = main
            }
            return links.map { _ in .missing }
        }
    }

    @Test(.timeLimit(.minutes(10)))
    @MainActor
    func theLinksOfAMillionCharacterBodyAreCheckedOffTheMainActor() async throws {
        let (body, asked, _) = Self.millionCharacterBody()
        let source = Reached()

        // Started on the main actor, as the editor's page asks for it.
        let checking = Task {
            await EditorModel.answers(for: asked, in: body, item: "self", links: source)
        }
        // The wait yields the main actor, so the other tests of the package go on while this one waits.
        try await reach { source.hasBeenReached }
        let answers = await checking.value

        #expect(!source.askedOnTheMainThread, "Placing the links in the body leaves the main actor.")
        #expect(answers.count == asked.count)
    }

    @Test(.timeLimit(.minutes(10)))
    @MainActor
    func aMillionCharacterBodyWithThousandsOfDistinctLinksIsAnsweredQuickly() async throws {
        let (body, asked, items) = Self.millionCharacterBody()
        #expect(body.count == 1_000_000)
        #expect(asked.count > 4_000)
        let links = Self.links(items)

        let clock = ContinuousClock()
        let started = clock.now
        let contexts = AuthoredLink.contexts(of: asked, in: body)
        let placed = started.duration(to: clock.now)
        let answers = await links.answers(for: contexts, in: "self")
        let answered = started.duration(to: clock.now)
        print(
            "Resolving \(asked.count) distinct links in a body of 1,000,000 characters: placed in \(placed), answered in \(answered)."
        )

        #expect(answers.count == asked.count)
        #expect(answers[0] == .missing)
        #expect(answers[1] == .item(LinkedItem(id: "topic-2", title: "Topic 2")))
        expectWithinSpeedLimit(placed, .seconds(1))
        expectWithinSpeedLimit(answered, .seconds(10))
    }
}
