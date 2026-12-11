import BrowserDesign
import Foundation
import TestSupport
import Testing

@testable import ItemEditor

/// What the app sends the page, and when it counts the page as showing the text.
@MainActor
struct EditorPageCallTests {
    private func controller() throws -> EditorPageController {
        EditorPageController(folder: try #require(ItemEditor.pageFolder), itemID: "item-1")
    }

    @Test func aCallWithTheWrongNumberOfValuesIsNotSent() throws {
        let controller = try controller()
        defer { controller.teardown() }
        var sent: [EditorPageFunction] = []
        controller.onPageCall = { sent.append($0) }

        controller.callPage(.setHeading, [], asserting: false)
        controller.callPage(.setHeading, ["a", "b"], asserting: false)
        controller.callPage(.format, ["bold"], asserting: false)
        #expect(sent.isEmpty, "A call with missing or extra values reaches the page as no call at all.")
        #expect(EditorPageFunction.setHeading.named([], asserting: false) == nil)
        #expect(EditorPageFunction.focus.named([1], asserting: false) == nil)

        controller.callPage(.setHeading, ["value"])
        #expect(sent == [.setHeading])
    }

    @Test func aSecondShowWhileTheFirstLoadIsUnansweredIsNotMarkedShownByTheFirstAnswer() throws {
        let controller = try controller()
        defer { controller.teardown() }
        controller.show("first")
        let second = controller.show("second")
        controller.pushAnswered(generation: second - 1, ran: true)
        #expect(!controller.textIsShown, "The page has not answered the load of the second text.")
        #expect(controller.hasShownText, "The first load did run in the page, so the page is still asked for its text.")

        controller.pushAnswered(generation: second, ran: true)
        #expect(controller.textIsShown)
    }

    @Test func aLoadThatDidNotReachThePageShowsNothing() throws {
        let controller = try controller()
        defer { controller.teardown() }
        let generation = controller.show("text")
        controller.pushAnswered(generation: generation, ran: false)
        #expect(!controller.textIsShown)
        #expect(!controller.hasShownText)
    }

    @Test func findSearchesOnlyTheWordsTypingStoppedAt() async throws {
        let controller = try controller()
        defer { controller.teardown() }
        controller.show("The tram, and the next tram.\n")
        #expect(await controller.loaded(timeout: .seconds(60)) == .nothing)
        var finds = 0
        controller.onPageCall = { if $0 == .find { finds += 1 } }
        let find = EditorFind(controller: controller)
        find.showFind()

        for query in ["t", "tr", "tra", "tram"] { find.query = query }
        #expect(await eventually { find.count == .found(current: 1, total: 2) })
        #expect(finds == 1, "A search for \"t\" ran ahead of \"tram\".")
    }

    @Test func theAppNeverCallsAFunctionThePageKeepsOnlyForTests() async throws {
        let list = try #require(
            EditorBridgeTests.pageFunctions, "The list of the page's functions was not found.")
        let testOnly = Set(list.filter { $0.value["testOnly"] as? Bool == true }.keys)
        #expect(testOnly == ["markdown", "replaceSource"])

        let controller = try controller()
        defer { controller.teardown() }
        var sent: Set<EditorPageFunction> = []
        controller.onPageCall = { sent.insert($0) }
        controller.apply(EditorHeadingPageTests.heading())
        controller.apply(EditorTextSettings(try untouchedPreferences()))
        controller.setTitle("Title")
        controller.show("Some text\n")
        #expect(await controller.loaded(timeout: .seconds(60)) == .nothing)

        controller.format(.bold)
        controller.link(nil)
        controller.undo()
        controller.redo()
        controller.focus()
        controller.refreshLinks()
        controller.takeKeyboardInTitle(at: 0..<0)
        _ = await controller.normalizedAddress("example.com")
        _ = await controller.offerTitle("New", replacing: "Title")
        _ = await controller.handOver()
        _ = await controller.handOverTitle()
        controller.show("More text\n")
        _ = await controller.loaded(timeout: .seconds(60))

        #expect(sent.contains(.load) && sent.contains(.reload) && sent.contains(.flush) && sent.contains(.format))
        #expect(
            sent.map(\.rawValue).filter(testOnly.contains).isEmpty,
            "The app called a function the page keeps only for tests.")
    }
}
