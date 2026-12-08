import Foundation
import Testing

@testable import ItemEditor

/// Holds the app's reading of the page's messages to `Page/bridge-messages.json`, which the page's own tests read too.
struct EditorBridgeTests {
    private static var list: [String: Any] {
        let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Page/bridge-messages.json")
        guard let data = try? Data(contentsOf: file),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return object
    }

    private func entries(_ key: String) throws -> [String: [String: Any]] {
        try #require(Self.list[key] as? [String: [String: Any]])
    }

    @Test func everyMessageOfThePageDecodes() throws {
        let host = try entries("host")
        #expect(host.count == 11)
        for (type, fields) in host {
            let body = fields.merging(["type": type]) { _, new in new }
            #expect(EditorMessage(body: body) != nil, "The message \(type) did not decode.")
        }
    }

    @Test func aMessageIsReadWithTheValuesTheTestListGives() throws {
        let host = try entries("host")
        func message(_ type: String) throws -> EditorMessage {
            let body = try #require(host[type]).merging(["type": type]) { _, new in new }
            return try #require(EditorMessage(body: body))
        }
        #expect(try message("ready") == .ready)
        #expect(try message("changed") == .changed("x", generation: 1))
        #expect(try message("hiddenText") == .hiddenText("x"))
        #expect(try message("openLink") == .openLink("https://example.com"))
        #expect(
            try message("openItemLink")
                == .openItemLink(item: "x", link: PageLink(page: ["raw": "[[x]]", "target": "x"])!))
        #expect(try message("copy") == .copy("x"))
        #expect(try message("titleChanged") == .titleChanged("x"))
        #expect(try message("titleVisibility") == .titleVisibility(true))
        guard case .state(let state) = try message("state") else {
            Issue.record("The state message did not decode as a state.")
            return
        }
        #expect(state.marks == ["bold"])
        #expect(state.block == .paragraph)
        #expect(state.generation == 1)
    }

    @Test func everyRequestForItemsDecodes() throws {
        let items = try entries("items")
        #expect(items.count == 2)
        for (type, fields) in items {
            let body = fields.merging(["type": type]) { _, new in new }
            #expect(ItemRequest(body: body) != nil, "The request \(type) did not decode.")
        }
        let suggest = try #require(items["suggest"]).merging(["type": "suggest"]) { _, new in new }
        #expect(ItemRequest(body: suggest) == .suggest("x", item: "x"))
    }

    @Test func theAppCallsExactlyTheFunctionsThePageDefines() throws {
        let page = try #require(Self.list["pageFunctions"] as? [String])
        #expect(Set(page) == Set(EditorPageFunction.allCases.map(\.rawValue)))
    }

    @Test func aMessageWithMissingFieldsOrAnUnknownTypeIsNotTaken() {
        #expect(EditorMessage(body: ["type": "changed", "markdown": "x"]) == nil)
        #expect(EditorMessage(body: ["type": "titleChanged"]) == nil)
        #expect(EditorMessage(body: ["type": "titleVisibility", "visible": "yes"]) == nil)
        #expect(EditorMessage(body: ["type": "somethingNew"]) == nil)
        #expect(EditorMessage(body: "not a dictionary") == nil)
        #expect(ItemRequest(body: ["type": "resolve", "item": "x", "links": [["raw": "[[x]]"]]]) == nil)
    }

    @Test func aChangeThatDidNotDecodeStillCarriesItsText() {
        #expect(EditorMessage.unreadableChange(["type": "changed", "markdown": "typed"]) == "typed")
        #expect(EditorMessage.unreadableChange(["type": "ready"]) == nil)
    }
}
