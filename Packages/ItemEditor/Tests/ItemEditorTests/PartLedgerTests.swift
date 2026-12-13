import Foundation
import Testing

@testable import ItemEditor

/// The bookkeeping of one part's saves, with no page, document or file.
struct PartLedgerTests {
    private let composed = "Caf\u{E9}"
    private let decomposed = "Cafe\u{301}"

    @Test func aSavedAnswerBasesThePartOnTheTextAtTheVersionItMade() throws {
        var ledger = PartLedger(held: "Old", version: 1)
        ledger.sent("New")
        ledger.returned()
        let answer = ledger.accepted("New", version: 2, draft: "New", directly: true)
        let acceptance = try #require(answer)
        #expect(acceptance == PartLedger.Acceptance(copy: nil, endedFailure: nil))
        #expect(sameBytes(ledger.held, "New"))
        #expect(ledger.version == 2)
        #expect(ledger.sending == nil)
        #expect(!ledger.isUnsaved("New"))
    }

    @Test func queuedTextCountsAsKept() {
        var ledger = PartLedger(held: "Old", version: 1)
        ledger.enqueued("New")
        #expect(sameBytes(ledger.kept, "New"))
        #expect(!ledger.isUnsaved("New"))
        #expect(ledger.isUnsaved("Old"))
    }

    /// A waits in the queue, and C, saved behind it, is answered first.
    @Test func aSettlementAfterANewerSavesDirectAnswerLeavesTheNewerText() {
        var ledger = PartLedger(held: "Old", version: 1)
        ledger.enqueued("A")
        _ = ledger.accepted("C", version: 3, draft: "C", directly: true)
        let older = ledger.accepted("A", version: 2, draft: "C", directly: false)
        #expect(older == nil)
        #expect(sameBytes(ledger.held, "C"))
        #expect(ledger.version == 3)
        #expect(ledger.queued == nil)
    }

    /// An answer with no version gives the version the save was based on, which can be older than the part's.
    @Test func aSettlementOfTheQueuedTextIsTakenWhateverItsVersion() throws {
        var ledger = PartLedger(held: "Old", version: 1)
        ledger.enqueued("A")
        ledger.enqueued("C")
        #expect(ledger.accepted("A", version: 2, draft: "C", directly: false) == nil)
        let answer = ledger.accepted("C", version: 1, draft: "C", directly: false)
        #expect(answer != nil)
        #expect(sameBytes(ledger.held, "C"))
        #expect(ledger.version == 2, "The version never goes back.")
        #expect(ledger.queued == nil)
        #expect(!ledger.isUnsaved("C"))
    }

    /// An answer with no version gives back the version the save was based on, which can be older than the part's.
    @Test func aDirectAnswerIsTakenWhateverItsVersion() throws {
        var ledger = PartLedger(held: "Theirs", version: 2)
        let answer = ledger.accepted("Mine", version: 1, draft: "Mine", directly: true)
        #expect(answer != nil)
        #expect(sameBytes(ledger.held, "Mine"))
        #expect(ledger.version == 2)
        #expect(!ledger.isUnsaved("Mine"))
    }

    @Test func anOlderAnswerLeavesQueuedTextThatIsNotItsOwn() {
        var ledger = PartLedger(held: "C", version: 3)
        ledger.enqueued("D")
        let older = ledger.accepted("A", version: 2, draft: "D", directly: false)
        #expect(older == nil)
        #expect(ledger.queued == "D")
    }

    @Test func aDirectAnswerClearsOlderQueuedText() throws {
        var ledger = PartLedger(held: "Old", version: 1)
        ledger.enqueued("A")
        let answer = ledger.accepted("C", version: 3, draft: "C", directly: true)
        #expect(answer != nil)
        #expect(ledger.queued == nil)
        #expect(sameBytes(ledger.held, "C"))
    }

    @Test func aSettlementLeavesNewerQueuedText() throws {
        var ledger = PartLedger(held: "Old", version: 1)
        ledger.enqueued("B")
        let answer = ledger.accepted("A", version: 2, draft: "B", directly: false)
        #expect(answer == nil, "B was sent after A, so A ends nothing.")
        #expect(ledger.queued == "B")
        #expect(sameBytes(ledger.kept, "B"))
        #expect(ledger.version == 2)
    }

    @Test func aSettlementOfTheQueuedTextTakesItOutOfTheQueue() throws {
        var ledger = PartLedger(held: "Old", version: 1)
        ledger.enqueued("A")
        let answer = ledger.accepted("A", version: 2, draft: "A", directly: false)
        #expect(answer != nil)
        #expect(ledger.queued == nil)
    }

    @Test func textThatDiffersOnlyInHowACharacterIsComposedIsOtherText() {
        var ledger = PartLedger(held: composed, version: 1)
        #expect(ledger.isUnsaved(decomposed))
        ledger.enqueued(composed)
        let older = ledger.accepted(decomposed, version: 0, draft: decomposed, directly: false)
        #expect(older == nil)
        #expect(ledger.queued == composed)
    }

    @Test func aFailureStaysWhileTheEditorHoldsExactlyTheTextThatFailed() throws {
        var ledger = PartLedger(held: "Old", version: 1)
        ledger.notKept("Failed", reason: "Refused.", directly: true)
        let answer = ledger.accepted("Other", version: 2, draft: "Failed", directly: true)
        let acceptance = try #require(answer)
        #expect(acceptance.endedFailure == nil)
        #expect(ledger.failed == "Failed")
        #expect(ledger.reason == "Refused.")
    }

    @Test func aFailureEndsWhenNewerTextIsSaved() throws {
        var ledger = PartLedger(held: "Old", version: 1)
        ledger.notKept("Failed", reason: "Refused.", directly: true)
        let answer = ledger.accepted("Newer", version: 2, draft: "Newer", directly: true)
        let acceptance = try #require(answer)
        #expect(acceptance.endedFailure == "Failed")
        #expect(ledger.failed == nil)
        #expect(ledger.reason == nil)
    }

    @Test func aFailureOfTheSavedTextEnds() throws {
        var ledger = PartLedger(held: "Old", version: 1)
        ledger.notKept("Failed", reason: "Refused.", directly: true)
        let answer = ledger.accepted("Failed", version: 2, draft: "Failed", directly: true)
        let acceptance = try #require(answer)
        #expect(acceptance.endedFailure == nil)
        #expect(ledger.failed == nil)
    }

    @Test func textNotKeptLeavesTheQueue() {
        var ledger = PartLedger(held: "Old", version: 1)
        ledger.enqueued("A")
        ledger.notKept("A", reason: "Held.", directly: false)
        #expect(ledger.queued == nil)
        #expect(ledger.failed == "A")
        #expect(ledger.reason == "Held.")
    }

    @Test func anAnswerForOlderTextNeverTakesThePlaceOfNewerFailedText() {
        var ledger = PartLedger(held: "Old", version: 1)
        ledger.enqueued("A")
        let newer = ledger.notKept("B", reason: "Held.", directly: true)
        let older = ledger.notKept("A", reason: "Held.", directly: false)
        #expect(newer)
        #expect(!older, "A was sent before B.")
        #expect(ledger.failed == "B")
        #expect(ledger.queued == nil, "A no longer waits.")

        ledger.enqueued("C")
        let later = ledger.notKept("C", reason: "Refused.", directly: false)
        let earlier = ledger.notKept("B", reason: "Held.", directly: false)
        #expect(later, "C was sent after B.")
        #expect(!earlier)
        #expect(ledger.failed == "C")
    }

    @Test func aSaveOnTheItemEndsTheCopyItsTextWasHeldFor() throws {
        var ledger = PartLedger(held: "Old", version: 1)
        ledger.enqueued("Mine")
        ledger.enqueued("Queued")
        ledger.keptAsCopy("Mine")
        ledger.holdForCopy("copy-1")
        let answer = ledger.accepted("Queued", version: 3, draft: "Typed", directly: false)
        let acceptance = try #require(answer)
        #expect(acceptance.copy == "copy-1")
        #expect(ledger.copy == nil)
    }

    @Test func textKeptAsACopyLeavesTheQueueAndEndsItsFailure() {
        var ledger = PartLedger(held: "Old", version: 1)
        ledger.notKept("Mine", reason: "Refused.", directly: true)
        ledger.enqueued("Mine")
        ledger.keptAsCopy("Mine")
        #expect(ledger.queued == nil)
        #expect(ledger.failed == nil)
        #expect(ledger.reason == nil)
        #expect(ledger.copy == nil)
    }

    @Test func aPartWithNothingTypedSinceItsCopyGoesBackToTheItem() {
        var ledger = PartLedger(held: "Old", version: 1)
        ledger.holdForCopy("copy-1")
        ledger.leftForItem("Theirs", version: 4)
        #expect(ledger.copy == nil)
        #expect(sameBytes(ledger.held, "Theirs"))
        #expect(ledger.version == 4)
        ledger.holdForCopy("copy-2")
        ledger.letCopyGo()
        #expect(ledger.copy == nil)
        #expect(ledger.version == 4)
    }

    @Test func showingTheItemsTextStartsAfreshButKeepsLateText() {
        var ledger = PartLedger(held: "Old", version: 1)
        ledger.notKept("Mine", reason: "Refused.", directly: true)
        ledger.holdForCopy("copy-1")
        ledger.reportedLate("Late", version: 1)
        ledger.lateEnqueued("Waiting")
        ledger.showedItem("Theirs", version: 5)
        #expect(ledger.copy == nil)
        #expect(ledger.failed == nil)
        #expect(sameBytes(ledger.held, "Theirs"))
        #expect(ledger.version == 5)
        #expect(ledger.late == [LateText(text: "Late", version: 1)])
        #expect(ledger.lateQueued == ["Waiting"])
    }

    @Test func aChangeElsewhereThatTheEditorHoldsEndsItsFailure() {
        var ledger = PartLedger(held: "Old", version: 1)
        ledger.notKept("Same", reason: "Refused.", directly: true)
        ledger.changedElsewhere("Same", version: 2, isDraft: true)
        #expect(ledger.failed == nil)
        #expect(ledger.version == 2)
        ledger.notKept("Mine", reason: "Refused.", directly: true)
        ledger.changedElsewhere("Theirs", version: 3, isDraft: false)
        #expect(ledger.failed == "Mine")
        #expect(sameBytes(ledger.held, "Theirs"))
    }

    @Test func lateTextIsSentInOrderAndItsSettlementIsKnownByItsText() {
        var ledger = PartLedger()
        ledger.reportedLate("First", version: 1)
        ledger.reportedLate("Second", version: 2)
        let oldest = ledger.nextLate()
        #expect(oldest == LateText(text: "First", version: 1))
        let rest = ledger.takeLate()
        #expect(rest == [LateText(text: "Second", version: 2)])
        let none = ledger.nextLate()
        #expect(none == nil)
        ledger.lateEnqueued(composed)
        let otherSettles = ledger.lateSettled(decomposed)
        #expect(!otherSettles)
        let settles = ledger.lateSettled(composed)
        #expect(settles)
        let settlesAgain = ledger.lateSettled(composed)
        #expect(!settlesAgain)
    }

    @Test func aNewFileGivesBackTheOneItReplaces() {
        var ledger = PartLedger()
        let first = Rescued(url: URL(filePath: "/first"), text: "One")
        let second = Rescued(url: URL(filePath: "/second"), text: "Two")
        let before = ledger.filed(first)
        #expect(before == nil)
        let replaced = ledger.filed(second)
        #expect(replaced == first)
        let letGo = ledger.fileLetGo()
        #expect(letGo == second)
        #expect(ledger.file == nil)
        let nothingLeft = ledger.fileLetGo()
        #expect(nothingLeft == nil)
    }

    // MARK: An update that holds the part's text

    @Test func anUpdateHoldingThePartsTextRaisesAnUntouchedPart() {
        var ledger = PartLedger(held: "Old", version: 1)
        ledger.confirmed("Old", version: 2)
        #expect(ledger.version == 2)
        #expect(sameBytes(ledger.held, "Old"))
    }

    /// Typing since and text that failed were typed over the held text, which the item still holds at the new version.
    @Test func anUpdateHoldingThePartsTextRaisesAPartWithTypingOrAFailure() {
        var ledger = PartLedger(held: "Old", version: 1)
        #expect(ledger.isUnsaved("New"))
        ledger.notKept("New", reason: "The connection dropped.", directly: true)
        ledger.confirmed("Old", version: 2)
        #expect(ledger.version == 2)
        #expect(ledger.failed == "New")
        #expect(ledger.isUnsaved("New"))
    }

    /// Late text and a file carry their own version and text, so the part's version can rise beside them.
    @Test func anUpdateHoldingThePartsTextRaisesAPartWithLateTextOrAFile() {
        var ledger = PartLedger(held: "Old", version: 2)
        ledger.reportedLate("Late", version: 1)
        _ = ledger.filed(Rescued(url: URL(filePath: "/tmp/late.md"), text: "Late"))
        ledger.confirmed("Old", version: 3)
        #expect(ledger.version == 3)
        #expect(ledger.nextLate() == LateText(text: "Late", version: 1))
    }

    @Test func anUpdateHoldingOtherTextLeavesTheVersion() {
        var ledger = PartLedger(held: composed, version: 1)
        ledger.confirmed(decomposed, version: 2)
        #expect(ledger.version == 1)
    }

    /// Text in the queue waits on the version it was sent on, which the core moves onto the version the save makes.
    @Test func anUpdateLeavesTheVersionOfAPartWithQueuedText() {
        var ledger = PartLedger(held: "Old", version: 1)
        ledger.enqueued("New")
        ledger.confirmed("Old", version: 2)
        #expect(ledger.version == 1)
    }

    /// Text typed since the part went to a copy goes to a file; the item's version is taken when the hold ends.
    @Test func anUpdateLeavesTheVersionOfAPartHeldForACopy() {
        var ledger = PartLedger(held: "Old", version: 1)
        ledger.keptAsCopy("New")
        ledger.holdForCopy("copy-1")
        ledger.confirmed("Old", version: 2)
        #expect(ledger.version == 1)
    }

    @Test func anOlderUpdateNeverLowersTheVersion() {
        var ledger = PartLedger(held: "Old", version: 3)
        ledger.confirmed("Old", version: 2)
        #expect(ledger.version == 3)
    }
}
