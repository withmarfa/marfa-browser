import BrowserCore
import BrowserDesign
import Foundation
import Testing

@testable import BrowserShell

/// Add Tag opens the tag picker: the open item's, in its panel, or one for the selected items.
@MainActor
struct TagCommandTests {
    @Test func addTagOnTheOpenItemOpensThePickerInItsPanel() throws {
        let rig = try Rig(world: [.make("a"), .make("b")])
        rig.model.sync()
        rig.model.open("a")
        rig.model.perform(.addTag)
        #expect(rig.model.sheets.infoPanelShown)
        #expect(rig.model.sheets.panelTagPickerShown)
        #expect(rig.model.sheets.tagSheet == nil)
    }

    @Test func addTagOnSeveralItemsOpensThePickerForThem() throws {
        let rig = try Rig(world: [.make("a"), .make("b")])
        rig.model.sync()
        rig.model.page.selectAll()
        rig.model.perform(.addTag)
        #expect(rig.model.sheets.tagSheet?.ids == ["a", "b"])
        #expect(!rig.model.sheets.panelTagPickerShown)
    }

    /// A tag some of the items carry shows a dash; choosing it gives it to all, and choosing it again takes it off all.
    @Test func aTagSomeOfTheItemsCarryIsMarkedAndChoosingItGivesItToAll() async throws {
        let rig = try Rig(world: [.make("a"), .make("b")])
        rig.backend.details = ["a": ItemDetail(tags: ["travel"]), "b": ItemDetail()]
        rig.model.sync()
        let picker = await rig.model.sheets.tagPickerModel(for: TagSheetTarget(ids: ["a", "b"]))
        picker.update(use: [TagUse(name: "travel", count: 3), TagUse(name: "reading", count: 2)])
        let travel = try #require(picker.rows.first { $0.id == "travel" })
        #expect(travel.kind == .tag(name: "travel", count: 3, mark: .some))
        #expect(picker.highlighted == "travel")

        await picker.choose(travel)
        #expect(rig.backend.applied.last?.0 == .addTag("travel"))
        #expect(rig.backend.applied.last?.1 == ["a", "b"])
        let all = try #require(picker.rows.first { $0.id == "travel" })
        #expect(all.kind == .tag(name: "travel", count: 4, mark: .on))

        await picker.choose(all)
        #expect(rig.backend.applied.last?.0 == .removeTag("travel"))
        #expect(rig.backend.applied.last?.1 == ["a", "b"])
        #expect(picker.rows.first { $0.id == "travel" }?.kind == .tag(name: "travel", count: 2, mark: .off))
    }

    /// The sheet reads every item's tags in one read of the copy, never an item panel per item.
    @Test func theSheetReadsTheItemsTagsInOneRead() async throws {
        let rig = try Rig(world: [.make("a"), .make("b"), .make("c")])
        rig.backend.details = ["a": ItemDetail(tags: ["travel"]), "b": ItemDetail(tags: ["travel"])]
        rig.model.sync()
        let picker = await rig.model.sheets.tagPickerModel(for: TagSheetTarget(ids: ["a", "b", "c"]))
        picker.update(use: [TagUse(name: "travel", count: 2)])
        #expect(rig.backend.detailAsked.isEmpty)
        #expect(rig.backend.tagsAsked == [["a", "b", "c"]])
        #expect(picker.rows.first?.kind == .tag(name: "travel", count: 2, mark: .some))
    }

    /// Where only some items take the tag, it is marked as on some of them, not all.
    @Test func aTagSomeItemsRefusedIsMarkedAsOnSomeOfThem() async throws {
        let rig = try Rig(world: [.make("a"), .make("b")])
        rig.backend.details = ["a": ItemDetail(), "b": ItemDetail()]
        rig.backend.failing = ["b"]
        rig.model.sync()
        let picker = await rig.model.sheets.tagPickerModel(for: TagSheetTarget(ids: ["a", "b"]))
        picker.update(use: [TagUse(name: "travel", count: 3)])
        let travel = try #require(picker.rows.first { $0.id == "travel" })
        await picker.choose(travel)
        #expect(picker.rows.first { $0.id == "travel" }?.kind == .tag(name: "travel", count: 4, mark: .some))
    }

    /// Over the most items whose tags are read, nothing is read and the sheet says no tag is marked.
    @Test func overTheMostItemsTheSheetSaysTagsAreNotMarked() async throws {
        let rig = try Rig()
        let many = (0...ShellSheets.mostItemsReadForTags).map { "item-\($0)" }
        _ = await rig.model.sheets.tagPickerModel(for: TagSheetTarget(ids: many))
        #expect(rig.backend.tagsAsked.isEmpty)
        #expect(TagSheet.note(count: many.count) == ShellWords.tagsNotMarked(ShellSheets.mostItemsReadForTags))
        #expect(TagSheet.note(count: ShellSheets.mostItemsReadForTags) == nil)
    }

    /// A refused name is offered as no new tag, and the write refuses it too, for a tag chosen from those in use.
    @Test func aTagMarfaWouldRefuseIsNotSent() async throws {
        let rig = try Rig(world: [.make("a")])
        rig.model.sync()
        let picker = await rig.model.sheets.tagPickerModel(for: TagSheetTarget(ids: ["a"]))
        for name in [" .. ", String(repeating: "a", count: TagName.longest + 1)] {
            picker.query = name
            #expect(picker.nameProblem != nil)
            await picker.returnKey()
        }
        picker.query = ""
        picker.update(use: [TagUse(name: "..", count: 1)])
        await picker.choose(try #require(picker.rows.first))
        #expect(picker.problem == ShellWords.notAccepted(ShellWords.tagProblem(.dotSegment)))
        #expect(rig.backend.applied.isEmpty)
    }
}
