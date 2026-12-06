import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Testing

@testable import MarfaConnection

@MainActor
struct MarfaChangesTests {
    private func write(
        _ id: String, _ kind: WriteKind = .updateItem, item: String? = "a", verdict: Verdict? = nil,
        body: JSONObject = [:]
    ) -> QueuedWrite {
        QueuedWrite(
            id: id, kind: kind, itemId: item, idempotencyKey: "k\(id)", verdict: verdict, body: body,
            queuedAt: "2026-01-01T00:00:00Z")
    }

    private func changes(_ queue: [QueuedWrite]) -> [HeldChange] {
        MarfaChanges.changes(
            of: HeldWrite.unsent(in: queue), in: queue,
            items: ["a": .init(title: "Plan", type: "core.note")],
            fields: ["core.note": .init(title: "title", body: "body")])
    }

    @Test func aWriteWithNoAnswerIsWaitingWithNoReasonAndNoText() {
        let held = changes([write("w", body: ["properties": .object(["body": .string("x")])])])
        #expect(held.count == 1)
        #expect(held[0].standing == .waiting)
        #expect(held[0].reason == nil)
        #expect(held[0].text == nil)
        #expect(held[0].itemTitle == "Plan")
        #expect(held[0].what == Words.changeText.string)
    }

    @Test func aRefusedWriteKeepsItsTextByteForByteAndGivesItsReason() {
        let text = "  Line one\r\n\tcafe\u{301}  \n"
        let refusal = Refusal(reason: "invalid", message: "The title is too long.")
        let held = changes([
            write(
                "w", verdict: .refused(refusal),
                body: ["properties": .object(["title": .string("T"), "body": .string(text)])])
        ])
        #expect(held[0].standing == .refused)
        #expect(held[0].reason == HeldReasons.why(refusal))
        #expect(held[0].text == KeptText(title: "T", body: text))
        #expect(!held[0].canSendAgain)
    }

    @Test func onlyAWriteTheCopySetAsideCanGoAgain() {
        #expect(MarfaChanges.canSendAgain(.dead))
        #expect(MarfaChanges.canSendAgain(.blocked(reason: .keySpent)))
        #expect(!MarfaChanges.canSendAgain(.blocked(reason: .credentialRefused)))
        #expect(!MarfaChanges.canSendAgain(.refused(Refusal(reason: "x"))))
        #expect(!MarfaChanges.canSendAgain(nil))
    }

    @Test func eachKindIsNamedByAWord() {
        #expect(MarfaChanges.what(of: write("w", .createItem)) == Words.changeNew.string)
        #expect(MarfaChanges.what(of: write("w", .addTag)) == Words.changeTag.string)
        #expect(MarfaChanges.what(of: write("w", .trashNamedItem)) == Words.changeBin.string)
    }

    @Test func combinedTextJoinsTitleAndBodyWithABlankLine() {
        #expect(KeptText(title: "T", body: "B\n").combined == "T\n\nB\n")
        #expect(KeptText(body: "B").combined == "B")
        #expect(KeptText().combined == nil)
    }

    @Test func sendAgainGoesThroughTheKeeper() async throws {
        let keeper = RecordingKeeper()
        let fake = WorkingCopy.fake(items: [])
        let sync = SyncStatus(copy: fake.copy, keeper: keeper)
        let reading = MarfaChanges(copy: fake.copy, keeper: keeper, sync: sync)
        await reading.sendAgain("w1")
        #expect(keeper.sentAgain == ["w1"])
        #expect(keeper.sends == 1)
    }
}
