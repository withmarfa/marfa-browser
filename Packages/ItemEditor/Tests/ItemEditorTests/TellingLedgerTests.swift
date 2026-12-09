import Foundation
import Testing

@testable import ItemEditor

/// What the person was told of unkept text and what they answered, with no page, document or file.
struct TellingLedgerTests {
    private let file = URL(filePath: "/Unsaved Text/Body.md")

    private func piece(_ text: String, in file: URL?, from source: UnkeptText.Source = .part(.body)) -> UnkeptText {
        UnkeptText(source: source, field: "Text", text: text, reason: "Refused.", file: file)
    }

    @Test func anAcknowledgedPieceStaysSoOnlyWhileItIsUnchanged() {
        var ledger = TellingLedger()
        ledger.acknowledge(piece("Mine", in: file))
        #expect(ledger.isAcknowledged(piece("Mine", in: file)))
        #expect(!ledger.isAcknowledged(piece("Mine, more", in: file)))
        #expect(!ledger.isAcknowledged(piece("Mine", in: URL(filePath: "/Unsaved Text/Body 2.md"))))
        #expect(!ledger.isAcknowledged(piece("Cafe\u{301}", in: file)))
    }

    @Test func textInNoFileIsNeverAcknowledgedOrTold() {
        var ledger = TellingLedger()
        let unfiled = piece("Mine", in: nil)
        ledger.acknowledge(unfiled)
        ledger.flushStarted(.body, with: [unfiled], editorShows: true)
        ledger.named([unfiled], of: .body)
        ledger.told(.body)
        #expect(!ledger.isAcknowledged(unfiled))
        #expect(!ledger.wasReported(unfiled))
    }

    @Test func aFlushTellsOfWhatItNamedOnlyOnceItsAnswerReachesTheReport() {
        var ledger = TellingLedger()
        let named = piece("Mine", in: file)
        ledger.flushStarted(.body, with: [named], editorShows: true)
        ledger.named([named], of: .body)
        #expect(!ledger.wasReported(named))
        ledger.told(.body)
        #expect(ledger.wasReported(named))
        #expect(!ledger.isAcknowledged(named))
    }

    @Test func aFlushWhileTheEditorShowsForgetsWhatAnEarlierFlushTold() {
        var ledger = TellingLedger()
        let named = piece("Mine", in: file)
        ledger.named([named], of: .body)
        ledger.told(.body)
        ledger.flushStarted(.body, with: [named], editorShows: true)
        #expect(!ledger.wasReported(named))
    }

    @Test func aFlushOfAStoppedSessionKeepsWhatAnEarlierFlushTold() {
        var ledger = TellingLedger()
        let named = piece("Mine", in: file)
        ledger.named([named], of: .body)
        ledger.told(.body)
        ledger.flushStarted(.body, with: [named], editorShows: false)
        #expect(ledger.wasReported(named))
    }

    @Test func quitAnywayAcknowledgesOnlyWhatTheQuitsFlushNamed() {
        var ledger = TellingLedger()
        let named = piece("Mine", in: file)
        let other = piece("Title", in: URL(filePath: "/Unsaved Text/Title.md"), from: .part(.title))
        ledger.named([named], of: .body)
        ledger.told(.body)
        ledger.wentAhead(over: [named, other])
        #expect(ledger.isAcknowledged(named))
        #expect(!ledger.isAcknowledged(other))
    }

    @Test func stoppingForgetsWhatWasToldAndWhatIsOnItsWay() {
        var ledger = TellingLedger()
        let named = piece("Mine", in: file)
        ledger.named([named], of: .body)
        ledger.told(.body)
        ledger.named([named], of: .title)
        ledger.stopped()
        #expect(!ledger.wasReported(named))
        ledger.told(.title)
        #expect(!ledger.wasReported(named))
    }

    @Test func aPageFailureNoOneSawIsToldByTheNextFlushThatReachesTheReport() {
        var ledger = TellingLedger()
        ledger.pageFailedUnseen(.body, reason: "The page didn’t answer.")
        ledger.flushStarted(.body, with: [], editorShows: false)
        #expect(ledger.retell(.body) == "The page didn’t answer.")
        #expect(ledger.untold[.body] == "The page didn’t answer.")
        ledger.told(.body)
        #expect(ledger.untold[.body] == nil)
        #expect(ledger.retell(.body) == nil)
    }

    @Test func aNewerPageFailureOutlivesTheTellingOfAnOlderOne() {
        var ledger = TellingLedger()
        ledger.pageFailedUnseen(.body, reason: "First.")
        ledger.flushStarted(.body, with: [], editorShows: false)
        _ = ledger.retell(.body)
        ledger.pageFailedUnseen(.body, reason: "Second.")
        ledger.told(.body)
        #expect(ledger.untold[.body] == "Second.")
    }

    @Test func filedTextGoesOnceThePersonAcknowledgesIt() {
        var ledger = TellingLedger()
        let id = UUID()
        ledger.file("Late", reason: "Closed.", at: nil, id: id)
        #expect(ledger.filed.map(\.file) == [nil])
        ledger.refiled(id, at: file)
        #expect(ledger.filed.map(\.file) == [file])
        ledger.acknowledge(piece("Late", in: file, from: .filed(id)))
        #expect(ledger.filed.isEmpty)
    }
}
