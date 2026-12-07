import BrowserCore
import BrowserDesign
import Foundation
import Testing

@testable import BrowserShell

/// Add Tag opens the tag picker: the open item's, in its panel, or one for the selected items.
@MainActor
struct TagCommandTests {
    @Test func addTagOnTheOpenItemOpensThePickerInItsPanel() {
        let rig = Rig(world: [.make("a"), .make("b")])
        rig.model.sync()
        rig.model.open("a")
        rig.model.perform(.addTag)
        #expect(rig.model.infoPanelShown)
        #expect(rig.model.panelTagPickerShown)
        #expect(rig.model.tagSheet == nil)
    }

    @Test func addTagOnSeveralItemsOpensThePickerForThem() {
        let rig = Rig(world: [.make("a"), .make("b")])
        rig.model.sync()
        rig.model.selectAll()
        rig.model.perform(.addTag)
        #expect(rig.model.tagSheet?.ids == ["a", "b"])
        #expect(!rig.model.panelTagPickerShown)
    }

    /// A tag some of the items carry shows a dash; choosing it gives it to all, and choosing it again takes it off all.
    @Test func aTagSomeOfTheItemsCarryIsMarkedAndChoosingItGivesItToAll() async throws {
        let rig = Rig(world: [.make("a"), .make("b")])
        rig.backend.details = ["a": ItemDetail(tags: ["travel"]), "b": ItemDetail()]
        rig.model.sync()
        let picker = await rig.model.tagPickerModel(for: TagSheetTarget(ids: ["a", "b"]))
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

    /// The command's own tag write holds to the same name rule as the picker.
    @Test func aTagMarfaWouldRefuseIsNotSent() async {
        let rig = Rig(world: [.make("a")])
        rig.model.sync()
        rig.model.open("a")
        #expect(await rig.model.addTag(" .. ", to: ["a"]) == Words.tagProblem(.dotSegment))
        #expect(await rig.model.addTag(String(repeating: "a", count: TagName.longest + 1), to: ["a"]) != nil)
        #expect(rig.backend.applied.isEmpty)
        #expect(await rig.model.addTag("  later ", to: ["a"]) == nil)
        #expect(rig.backend.applied.last?.0 == .addTag("later"))
    }
}
