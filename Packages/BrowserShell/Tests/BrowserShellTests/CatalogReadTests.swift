import BrowserCore
import Foundation
import TestSupport
import Testing

@testable import BrowserShell

private struct Refused: Error {}

@MainActor
struct CatalogReadTests {
    private let note = TypeEntry(id: "core.note", label: "Note", plural: "Notes")

    @Test func aFailedReadLeavesTheLastTypesViewsAndTagsInPlace() async throws {
        let rig = try Rig()
        rig.backend.typeList = [note]
        rig.backend.viewList = [NamedItem(id: "v1", title: "Reading")]
        rig.backend.tagList = [TagUse(name: "later", count: 2)]
        await rig.marfa.catalog.read()
        #expect(rig.marfa.catalog.types == [note])

        rig.backend.catalogFailure = Refused()
        rig.backend.typeList = []
        rig.backend.viewList = []
        rig.backend.tagList = []
        await rig.marfa.catalog.read()
        #expect(rig.marfa.catalog.types == [note])
        #expect(rig.marfa.catalog.savedViews == [NamedItem(id: "v1", title: "Reading")])
        #expect(rig.marfa.catalog.tags == [TagUse(name: "later", count: 2)])
    }

    @Test func aReadThatWorksAgainReplacesWhatWasKept() async throws {
        let rig = try Rig()
        rig.backend.tagList = [TagUse(name: "later", count: 2)]
        await rig.marfa.catalog.read()
        rig.backend.catalogFailure = Refused()
        await rig.marfa.catalog.read()
        rig.backend.catalogFailure = nil
        rig.backend.tagList = []
        await rig.marfa.catalog.read()
        #expect(rig.marfa.catalog.tags.isEmpty)
    }

    @Test func theViewsAreKnownToBeNoneOnlyAfterAReadOfAWholeCopy() async throws {
        let rig = try Rig()
        rig.backend.catalogFailure = Refused()
        await rig.marfa.catalog.read()
        #expect(rig.marfa.catalog.hasRead)
        #expect(!rig.marfa.catalog.viewsAreWhole)
        #expect(rig.marfa.catalog.viewsFailure != nil)

        rig.backend.catalogFailure = nil
        rig.backend.viewsAreWhole = false
        await rig.marfa.catalog.read()
        #expect(!rig.marfa.catalog.viewsAreWhole)
        #expect(rig.marfa.catalog.viewsFailure == nil)

        rig.backend.viewsAreWhole = true
        await rig.marfa.catalog.read()
        #expect(rig.marfa.catalog.viewsAreWhole)
    }

    @Test func aCatalogThatCannotBeReadAtFirstStaysEmptyAsBefore() async throws {
        let rig = try Rig()
        rig.backend.catalogFailure = Refused()
        await rig.marfa.catalog.read()
        #expect(rig.marfa.catalog.types.isEmpty)
        #expect(rig.marfa.catalog.savedViews.isEmpty)
        #expect(rig.marfa.catalog.tags.isEmpty)
    }

    @Test func theTagsRestAfterAReadOfThemAndNothingElseWaitsForThem() async throws {
        let backend = try Rig().backend
        var time = ContinuousClock.now
        var waits: [Duration] = []
        let catalog = MarfaCatalog(
            backend: backend,
            pause: {
                waits.append($0)
                time = time.advanced(by: $0)
            }, now: { time })
        let following = Task { await catalog.follow() }
        defer { following.cancel() }
        try await reach { catalog.hasRead }

        // A read of the tags that takes 150 ms, with a change to a tag and to a view meanwhile.
        let (gate, open) = AsyncStream<Void>.makeStream()
        backend.tagGates = [gate]
        backend.changeCatalog(.tags)
        try await reach { backend.tagReads == 2 }
        time = time.advanced(by: .milliseconds(150))
        let viewReads = backend.viewReads
        backend.changeCatalog([.tags, .views])
        try await reach { backend.viewReads == viewReads + 1 }
        #expect(backend.tagReads == 2, "One read of the tags at a time.")
        open.finish()

        try await reach { backend.tagReads == 3 }
        #expect(waits.first == .milliseconds(250))
        #expect(waits.last.map { $0 >= .milliseconds(1_250) && $0 <= MarfaCatalog.longestRest } == true)
    }
}

@MainActor
struct TargetCountTests {
    private func rig(_ count: Int) throws -> Rig {
        let rig = try Rig(world: (0..<count).map { .make("r\($0)") })
        rig.model.sync()
        return rig
    }

    @Test func withNothingChosenNoCommandThatNeedsAnItemCanRun() throws {
        let rig = try rig(3)
        #expect(rig.model.targetCount == 0)
        #expect(rig.model.singleTarget == nil)
        for command in [BrowserCommand.archive, .moveToBin, .openItem, .quickLook, .copyLink, .addTag, .changeType] {
            #expect(!rig.model.isEnabled(command), "\(command.id)")
        }
    }

    @Test func oneChosenItemEnablesTheCommandsForOneAndNamesTheItem() throws {
        let rig = try rig(3)
        rig.model.page.click(1, command: false, shift: false)
        #expect(rig.model.targetCount == 1)
        #expect(rig.model.singleTarget == "r1")
        for command in [BrowserCommand.archive, .moveToBin, .openItem, .quickLook, .copyLink, .addTag, .changeType] {
            #expect(rig.model.isEnabled(command), "\(command.id)")
        }
    }

    @Test func manyChosenItemsEnableOnlyTheCommandsForMany() throws {
        let rig = try rig(5)
        rig.model.page.selectAll()
        #expect(rig.model.targetCount == 5)
        #expect(rig.model.singleTarget == nil)
        #expect(rig.model.targets == ["r0", "r1", "r2", "r3", "r4"], "Actions still get the IDs in order.")
        #expect(rig.model.isEnabled(.archive))
        #expect(rig.model.isEnabled(.moveToBin))
        for command in [BrowserCommand.openItem, .openInNewWindow, .quickLook, .copyLink, .changeType] {
            #expect(!rig.model.isEnabled(command), "\(command.id)")
        }
    }

    @Test func anOpenItemWithNothingSelectedIsTheOneTarget() throws {
        let rig = try rig(3)
        rig.model.open("r2", as: .fullPane)
        #expect(rig.model.page.selection.isEmpty)
        #expect(rig.model.targetCount == 1)
        #expect(rig.model.singleTarget == "r2")
        #expect(rig.model.isEnabled(.copyLink))
        #expect(rig.model.isEnabled(.archive))
    }

    @Test func theCountAndTheTargetsAgreeWhateverIsChosen() throws {
        let rig = try rig(4)
        #expect(rig.model.targetCount == rig.model.targets.count)
        rig.model.page.click(0, command: false, shift: false)
        #expect(rig.model.targetCount == rig.model.targets.count)
        rig.model.page.selectAll()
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
