import BrowserCore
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

    static var pageFunctions: [String: [String: Any]]? { list["pageFunctions"] as? [String: [String: Any]] }

    private func entries(_ key: String) throws -> [String: [String: Any]] {
        try #require(Self.list[key] as? [String: [String: Any]])
    }

    @Test func everyMessageOfThePageDecodes() throws {
        let host = try entries("host")
        #expect(host.count == 18)
        for (type, fields) in host {
            let body = fields.merging(["type": type]) { _, new in new }
            #expect(EditorMessage(body: body) != nil, "The message \(type) did not decode.")
        }
    }

    @Test func theCaretInMarkdownKeptAsSourceHasNoStyle() throws {
        var body = try #require(try entries("host")["state"])
        body["type"] = "state"
        body["block"] = ["type": "literalMarkdown"]
        guard case .state(let caret)? = EditorMessage(body: body) else {
            Issue.record("The message did not decode.")
            return
        }
        #expect(caret.block == .literalMarkdown)
        #expect(!Format.body.isActive(in: caret))
    }

    @Test func aMessageIsReadWithTheValuesTheTestListGives() throws {
        let host = try entries("host")
        func message(_ type: String) throws -> EditorMessage {
            let body = try #require(host[type]).merging(["type": type]) { _, new in new }
            return try #require(EditorMessage(body: body))
        }
        #expect(try message("ready") == .ready)
        #expect(try message("changed") == .changed("x", generation: 1, sequence: 1))
        #expect(
            try message("spliced")
                == .spliced(PageSplice(generation: 1, sequence: 1, start: 0, removed: 0, inserted: "x", length: 1)))
        #expect(try message("hiddenText") == .hiddenText("x"))
        #expect(try message("openLink") == .openLink("https://example.com"))
        #expect(
            try message("openItemLink")
                == .openItemLink(item: "x", link: PageLink(page: ["raw": "[[x]]", "target": "x"])!))
        #expect(try message("copy") == .copy("x"))
        #expect(try message("titleChanged") == .titleChanged("x"))
        #expect(try message("titleVisibility") == .titleVisibility(true))
        #expect(try message("titleFocus") == .titleFocus(true))
        #expect(
            try message("findState") == .findState(FoundText(query: "x", current: 1, total: 1, totalIsAtLeast: true)))
        #expect(try message("outline") == .outline([MarkdownHeading(level: 1, text: "x")]))
        #expect(try message("headingInView") == .headingInView(0))
        #expect(EditorMessage(body: ["type": "headingInView", "index": NSNull()]) == .headingInView(nil))
        #expect(try message("filesLeftOut") == .filesLeftOut(.notAPicture))
        #expect(try message("picturesNotPlaced") == .picturesNotPlaced([PlacedPicture(reference: "x.png", alt: "x")]))
        #expect(
            try message("state")
                == .state(
                    CaretState(
                        marks: ["bold"], block: .paragraph, quoted: false, inTable: false, sourceMode: false,
                        canUndo: false, canRedo: false, formats: [:])))
        #expect(try message("error") == .error("x"))
        #expect(try message("diagnostic") == .diagnostic("x"))
    }

    @Test func everyRequestForItemsDecodes() throws {
        let items = try entries("items")
        #expect(items.count == 4)
        for (type, fields) in items {
            let body = fields.merging(["type": type]) { _, new in new }
            #expect(ItemRequest(body: body) != nil, "The request \(type) did not decode.")
        }
        let suggest = try #require(items["suggest"]).merging(["type": "suggest"]) { _, new in new }
        #expect(ItemRequest(body: suggest) == .suggest("x", item: "x"))
        let resolve = try #require(items["resolve"]).merging(["type": "resolve"]) { _, new in new }
        #expect(ItemRequest(body: resolve) == .resolve(item: "x", links: [PageLink(raw: "[[x]]", target: "x")]))
        let importPicture = try #require(items["importPicture"]).merging(["type": "importPicture"]) { _, new in new }
        #expect(
            ItemRequest(body: importPicture)
                == .importPicture(
                    item: "x", data: Data("x".utf8), mimeType: "image/png", name: "x.png",
                    earlier: [PlacedPicture(reference: "y.png", alt: "y")]))
        let exportPicture = try #require(items["exportPicture"]).merging(["type": "exportPicture"]) { _, new in new }
        #expect(ItemRequest(body: exportPicture) == .exportPicture(item: "x", reference: "x.png"))
    }

    @Test func theAppCallsExactlyTheFunctionsThePageDefinesWithTheArgumentsItNames() throws {
        let page = try #require(Self.list["pageFunctions"] as? [String: [String: Any]])
        #expect(Set(page.keys) == Set(EditorPageFunction.allCases.map(\.rawValue)))
        for function in EditorPageFunction.allCases {
            let listed = page[function.rawValue]?["arguments"] as? [String]
            #expect(listed == function.arguments, "The arguments of \(function.rawValue) differ from the list.")
        }
    }

    @Test func everyAnswerOfThePageThatTheAppReadsDecodes() throws {
        let page = try #require(Self.list["pageFunctions"] as? [String: [String: Any]])
        let answered = page.filter { $0.value["answer"] != nil }.map(\.key)
        #expect(Set(answered) == ["flush", "insertPictures"], "Each answer the list gives is read by the app.")
        #expect(page["insertPictures"]?["answer"] as? Bool == true)
        let answer = page["flush"]?["answer"]
        #expect(FlushAnswer(page: answer)?.text == HandedOverText(markdown: "x", generation: 1))
        #expect(FlushAnswer(page: answer)?.sequence == 1)
        #expect(FlushAnswer(page: ["markdown": "x", "generation": 1]) == nil)
        #expect(FlushAnswer(page: "x") == nil)
    }

    @Test func aCallNamesItsFunctionAndItsArgumentsAndTakesTheValuesByName() throws {
        #expect(EditorPageFunction.undo.expression == "window.editor.undo(expected)")
        #expect(EditorPageFunction.focus.expression == "window.editor.focus()")
        let values = try #require(EditorPageFunction.format.named(["bold", NSNull(), 3]))
        #expect(Set(values.keys) == ["command", "arg", "expected"])
        #expect(values["expected"] as? Int == 3)
    }

    @Test func aMessageWithMissingFieldsOrAnUnknownTypeIsNotTaken() {
        #expect(EditorMessage(body: ["type": "changed", "markdown": "x", "generation": 1]) == nil)
        #expect(EditorMessage(body: ["type": "spliced", "generation": 1, "sequence": 1, "start": 0]) == nil)
        #expect(EditorMessage(body: ["type": "titleChanged"]) == nil)
        #expect(EditorMessage(body: ["type": "titleVisibility", "visible": "yes"]) == nil)
        #expect(EditorMessage(body: ["type": "titleFocus", "focused": "yes"]) == nil)
        // A heading left out would move every one after it, so the outline is taken whole or not at all.
        let outline: [[String: Any]] = [["level": 1, "text": "x"], ["level": 7, "text": "y"]]
        #expect(EditorMessage(body: ["type": "outline", "headings": outline]) == nil)
        #expect(EditorMessage(body: ["type": "somethingNew"]) == nil)
        #expect(EditorMessage(body: "not a dictionary") == nil)
        #expect(ItemRequest(body: ["type": "resolve", "item": "x", "links": [["raw": "[[x]]"]]]) == nil)
    }

    @Test func aChangeThatDidNotDecodeStillCarriesItsText() {
        #expect(EditorMessage.unreadableChange(["type": "changed", "markdown": "typed"]) == "typed")
        #expect(EditorMessage.unreadableChange(["type": "ready"]) == nil)
    }
}
