import BrowserCore
import Foundation
import Testing

@testable import BrowserShell

private struct Refused: Error {}

@MainActor
struct CatalogReadTests {
    private let note = TypeEntry(id: "core.note", label: "Note", plural: "Notes")

    @Test func aFailedReadLeavesTheLastTypesViewsAndTagsInPlace() async {
        let rig = Rig()
        rig.backend.typeList = [note]
        rig.backend.viewList = [NamedItem(id: "v1", title: "Reading")]
        rig.backend.tagList = [TagUse(name: "later", count: 2)]
        await rig.model.loadCatalog()
        #expect(rig.model.types == [note])

        rig.backend.catalogFailure = Refused()
        rig.backend.typeList = []
        rig.backend.viewList = []
        rig.backend.tagList = []
        await rig.model.loadCatalog()
        await rig.model.refreshTags()
        #expect(rig.model.types == [note])
        #expect(rig.model.savedViews == [NamedItem(id: "v1", title: "Reading")])
        #expect(rig.model.tags == [TagUse(name: "later", count: 2)])
    }

    @Test func aReadThatWorksAgainReplacesWhatWasKept() async {
        let rig = Rig()
        rig.backend.tagList = [TagUse(name: "later", count: 2)]
        await rig.model.loadCatalog()
        rig.backend.catalogFailure = Refused()
        await rig.model.loadCatalog()
        rig.backend.catalogFailure = nil
        rig.backend.tagList = []
        await rig.model.loadCatalog()
        #expect(rig.model.tags.isEmpty)
    }

    @Test func aCatalogThatCannotBeReadAtFirstStaysEmptyAsBefore() async {
        let rig = Rig()
        rig.backend.catalogFailure = Refused()
        await rig.model.loadCatalog()
        #expect(rig.model.types.isEmpty)
        #expect(rig.model.savedViews.isEmpty)
        #expect(rig.model.tags.isEmpty)
    }

    @Test func aBackendTellsWhatChangedToEveryStreamItGave() async {
        let backend = FakeBackend()
        var first = backend.catalogChanges().makeAsyncIterator()
        var second = backend.catalogChanges().makeAsyncIterator()
        backend.sendCatalogChange([.tags, .views])
        #expect(await first.next() == [.tags, .views])
        #expect(await second.next() == [.tags, .views])
    }
}

@MainActor
struct TargetCountTests {
    private func rig(_ count: Int) -> Rig {
        let rig = Rig(world: (0..<count).map { .make("r\($0)") })
        rig.model.sync()
        return rig
    }

    @Test func withNothingChosenNoCommandThatNeedsAnItemCanRun() {
        let rig = rig(3)
        #expect(rig.model.targetCount == 0)
        #expect(rig.model.singleTarget == nil)
        for command in [BrowserCommand.archive, .moveToBin, .openItem, .quickLook, .copyLink, .addTag, .changeType] {
            #expect(!rig.model.isEnabled(command), "\(command.id)")
        }
    }

    @Test func oneChosenItemEnablesTheCommandsForOneAndNamesTheItem() {
        let rig = rig(3)
        rig.model.click(1, command: false, shift: false)
        #expect(rig.model.targetCount == 1)
        #expect(rig.model.singleTarget == "r1")
        for command in [BrowserCommand.archive, .moveToBin, .openItem, .quickLook, .copyLink, .addTag, .changeType] {
            #expect(rig.model.isEnabled(command), "\(command.id)")
        }
    }

    @Test func manyChosenItemsEnableOnlyTheCommandsForMany() {
        let rig = rig(5)
        rig.model.selectAll()
        #expect(rig.model.targetCount == 5)
        #expect(rig.model.singleTarget == nil)
        #expect(rig.model.targets == ["r0", "r1", "r2", "r3", "r4"], "Actions still get the IDs in order.")
        #expect(rig.model.isEnabled(.archive))
        #expect(rig.model.isEnabled(.moveToBin))
        for command in [BrowserCommand.openItem, .openInNewWindow, .quickLook, .copyLink, .changeType] {
            #expect(!rig.model.isEnabled(command), "\(command.id)")
        }
    }

    @Test func anOpenItemWithNothingSelectedIsTheOneTarget() {
        let rig = rig(3)
        rig.model.open("r2", as: .fullPane)
        #expect(rig.model.selection.isEmpty)
        #expect(rig.model.targetCount == 1)
        #expect(rig.model.singleTarget == "r2")
        #expect(rig.model.isEnabled(.copyLink))
        #expect(rig.model.isEnabled(.archive))
    }

    @Test func theCountAndTheTargetsAgreeWhateverIsChosen() {
        let rig = rig(4)
        #expect(rig.model.targetCount == rig.model.targets.count)
        rig.model.click(0, command: false, shift: false)
        #expect(rig.model.targetCount == rig.model.targets.count)
        rig.model.selectAll()
        #expect(rig.model.targetCount == rig.model.targets.count)
        rig.model.open("r3", as: .fullPane)
        #expect(rig.model.targetCount == rig.model.targets.count)
        #expect(rig.model.singleTarget == (rig.model.targets.count == 1 ? rig.model.targets.first : nil))
    }

    @Test func theSearchAsksWhetherACommandCanRunOnceForEachCandidate() {
        var asked: [String] = []
        let candidates = [BrowserCommand.archive, .unarchive, .addTag, .moveToBin, .archive]
        let found = PaletteResults.narrow(
            candidates, to: "a", title: \.title,
            isEnabled: {
                asked.append($0.id)
                return $0.id != BrowserCommand.archive.id
            })
        #expect(!found.isEmpty)
        #expect(asked.count == found.count, "One question for each candidate that matched, however it sorts.")
    }
}
