import BrowserCore
import Foundation
import Marfa
import TestSupport
import Testing

@testable import OwnerPages

/// A page's draft as the owner's pages go: it is saved, or it stays on the list and is reported, and never dropped.
@MainActor
struct DraftLettingGoTests {
    @MainActor final class Holder: OwnerDraftHolding {
        var hasUnsavedDraft = true
        var answer: OwnerFailure?
        var gate: AsyncStream<Void>?
        private(set) var saves = 0

        func saveDraft() async -> OwnerFailure? {
            saves += 1
            if let gate { for await _ in gate { break } }
            if answer == nil { hasUnsavedDraft = false }
            return answer
        }
    }

    private func context(_ unsaved: UnsavedText) throws -> OwnerContext {
        let url = try #require(URL(string: "http://127.0.0.1:9"))
        return OwnerContext(
            server: try Server(url: url, key: "mk_test"), grants: FixedGrants.everything, unsaved: unsaved)
    }

    private func told(_ unsaved: UnsavedText) -> () -> [UnkeptTextReport] {
        var reports: [UnkeptTextReport] = []
        unsaved.tellNotKept = { reports.append($0) }
        return { reports }
    }

    @Test func aDraftIsSavedAsThePagesGo() async throws {
        let unsaved = UnsavedText()
        let reports = told(unsaved)
        let context = try context(unsaved)
        let holder = Holder()
        var slot = DraftSlot()
        slot.register("Settings", holder: holder, in: context)

        await slot.unregister(from: context)?.value

        #expect(holder.saves == 1)
        #expect(unsaved.count == 0)
        #expect(reports().isEmpty)
    }

    @Test func aDraftThatCannotBeSavedStaysListedAndIsReportedWithoutItsText() async throws {
        let unsaved = UnsavedText()
        let reports = told(unsaved)
        let context = try context(unsaved)
        let holder = Holder()
        holder.answer = .offline
        var slot = DraftSlot()
        slot.register("Keys", holder: holder, in: context)

        await slot.unregister(from: context)?.value

        let report = try #require(reports().first)
        #expect(report.failures.map(\.name) == ["Keys"])
        #expect(report.text == nil, "A draft may hold a secret, which the app never shows again.")
        #expect(unsaved.count == 1)
        #expect(await unsaved.flushAll(reportShown: true).failures.map(\.name) == ["Keys"], "A quit still lists it.")
    }

    @Test func aDraftWhoseSaveNeverAnswersIsReportedAfterTheTimeLimit() async throws {
        let unsaved = UnsavedText(timeout: .milliseconds(50))
        let reports = told(unsaved)
        let context = try context(unsaved)
        let holder = Holder()
        let (gate, open) = AsyncStream<Void>.makeStream()
        holder.gate = gate
        var slot = DraftSlot()
        slot.register("Settings", holder: holder, in: context)

        await slot.unregister(from: context)?.value

        #expect(reports().first?.failures.map(\.reason) == ["It did not finish saving in time."])
        #expect(unsaved.count == 1)
        open.yield()
        open.finish()
        #expect(await eventually { unsaved.count == 0 }, "The save landed, so a quit has nothing to ask about.")
    }

    @Test func aDraftLetGoKeepsNothingAndTellsNothing() async throws {
        let unsaved = UnsavedText()
        let reports = told(unsaved)
        let context = try context(unsaved)
        let holder = Holder()
        holder.hasUnsavedDraft = false
        var slot = DraftSlot()
        slot.register("Settings", holder: holder, in: context)

        await slot.unregister(from: context)?.value

        #expect(holder.saves == 0)
        #expect(unsaved.count == 0)
        #expect(reports().isEmpty)
    }

    @Test func pagesThatReturnTakeTheDraftBackOntoTheListOnce() async throws {
        let unsaved = UnsavedText()
        _ = told(unsaved)
        let context = try context(unsaved)
        let holder = Holder()
        holder.answer = .offline
        var slot = DraftSlot()
        slot.register("Keys", holder: holder, in: context)
        await slot.unregister(from: context)?.value

        slot.register("Keys", holder: holder, in: context)

        #expect(unsaved.count == 1, "The draft is listed once, by the page that shows it again.")
    }
}
