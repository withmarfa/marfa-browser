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

    /// The changes for `queue`, each write standing as `standing`.
    private func changes(_ queue: [QueuedWrite], standing: WriteStanding) -> [HeldChange] {
        MarfaChanges.changes(
            of: queue.map { HeldWrite(id: $0.id, itemID: $0.itemId, standing: standing, dependsOn: $0.dependsOn) },
            in: queue, items: ["a": .init(title: "Plan", type: "core.note")],
            fields: ["core.note": .init(title: "title", body: "body")])
    }

    @Test func aWriteWithNoAnswerIsWaitingWithNoReasonAndNoText() {
        let held = changes([write("w", body: ["properties": .object(["body": .string("x")])])], standing: .willSend)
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
        let held = changes(
            [
                write(
                    "w", verdict: .refused(refusal),
                    body: ["properties": .object(["title": .string("T"), "body": .string(text)])])
            ], standing: .refused)
        #expect(held[0].standing == .refused)
        #expect(held[0].reason == HeldReasons.why(refusal))
        #expect(held[0].text?.title == "T")
        #expect(sameBytes(held[0].text?.body, text))
        #expect(!held[0].canSendAgain)
    }

    /// A write this Mac did not send because the write it waited for was refused says what that was, in plain words, and
    /// never the copy's own name for it.
    @Test func aWriteNotSentForTheWriteItWaitedForSaysWhatThatWas() {
        let upload = write("u", .uploadBlob, verdict: .refused(Refusal(reason: "bad", code: "validation_error")))
        var create = write(
            "c", .createItem, item: "b", verdict: .refused(Refusal(reason: "the upload_blob it waits for was refused")))
        create.dependsOn = ["u"]
        let reason = changes([upload, create], standing: .refused).first { $0.id == "c" }?.reason
        #expect(reason == Words.saveNotSentWaitedFor(Words.waitedForFile.string))
        #expect(reason?.contains("upload_blob") == false)

        var orphan = write("o", verdict: .refused(Refusal(reason: "the create_item it waits for was dead")))
        orphan.dependsOn = ["gone"]
        #expect(
            changes([orphan], standing: .refused)[0].reason
                == Words.saveNotSentWaitedFor(Words.waitedForChange.string))
    }

    /// Each refusal reads as a sentence that says what was not saved and why, with no code or field name in it.
    @Test func aRefusalIsWrittenInPlainWords() {
        let delete = HeldReasons.Write(write: write("d", .deleteItem))
        #expect(
            HeldReasons.why(Refusal(reason: "the delete has no confirmed server version"), about: delete)
                == Words.saveNotSentUnread.string)
        #expect(HeldReasons.why(Refusal(reason: "x", code: "item_not_found")) == Words.saveRefusedMissing.string)
        #expect(HeldReasons.why(Refusal(reason: "x", code: "unknown_type")) == Words.saveRefusedType.string)
        #expect(HeldReasons.why(Refusal(reason: "x", code: "edge_cycle")) == Words.saveRefusedLink.string)
        #expect(HeldReasons.why(Refusal(reason: "x", code: "internal_error")) == Words.saveRefusedPlain.string)
        #expect(
            HeldReasons.why(Refusal(reason: "x", code: "validation_error", message: "The file is empty."))
                == "Your Marfa did not accept this change: The file is empty.")
    }

    /// The Marfa names a fault by a JSON pointer into what was sent, which no reason shows.
    @Test(arguments: [
        ("/properties/due_on", "Your Marfa did not accept Due: No."),
        ("/properties/due_on/1", "Your Marfa did not accept Due: No."),
        ("/properties/a~1b~0c", "Your Marfa did not accept a/b~c: No."),
        ("/tags/1", "Your Marfa did not accept tags: No."),
        ("/properties", "Your Marfa did not accept this change: Refused."),
        ("/properties/", "Your Marfa did not accept this change: Refused."),
        ("/", "Your Marfa did not accept this change: Refused."),
        ("", "Your Marfa did not accept this change: Refused."),
    ])
    func aRefusedFieldIsNamedByItsLabel(pointer: String, words: String) {
        let refusal = Refusal(
            reason: "x", code: "invalid_properties", message: "Refused.",
            fields: [FieldRefusal(field: pointer, message: "No.")])
        #expect(HeldReasons.why(refusal, about: HeldReasons.Write(labels: ["due_on": "Due"])) == words)
    }

    @Test func onlyAWriteTheCopySetAsideCanGoAgain() {
        #expect(MarfaChanges.canSendAgain(.dead))
        #expect(MarfaChanges.canSendAgain(.blocked(reason: .keySpent)))
        #expect(!MarfaChanges.canSendAgain(.blocked(reason: .credentialRefused)))
        #expect(!MarfaChanges.canSendAgain(.blocked(reason: .serverRestored)))
        #expect(!MarfaChanges.canSendAgain(.blocked(reason: .instanceChanged)))
        #expect(!MarfaChanges.canSendAgain(.refused(Refusal(reason: "x"))))
        #expect(!MarfaChanges.canSendAgain(nil))
    }

    /// A property change refused after its control closed carries its value, so Copy Text gives it back, and is named by
    /// its property.
    @Test func aRefusedExactUpdateOfAPropertyKeepsItsValueAndIsNamedByIt() async throws {
        var item = Fixtures.item("a", title: "Trip")
        item.properties["place"] = .string("Lisbon")
        let fake = Fixtures.fake([item])
        let refusal = Refusal(reason: "version_conflict", message: "The item has changed.")
        fake.verdict = { _ in .refused(refusal) }
        let version = try #require(try await fake.copy.items.get("a")).version
        _ = try await fake.copy.items.updateAsRead(
            "a", Edit(properties: ["place": .string("Porto")], baseVersion: version, exact: true))
        _ = try await fake.copy.queue.drain()
        let keeper = driver(fake)
        let held = try await MarfaChanges(
            copy: fake.copy, keeper: keeper, sync: SyncStatus(copy: fake.copy, keeper: keeper)
        )
        .heldChanges()
        let change = try #require(held.first)
        #expect(change.standing == .refused)
        #expect(change.what != Words.changeText.string)
        #expect(change.what.localizedCaseInsensitiveContains("place"))
        let copied = try #require(change.text?.combined)
        #expect(copied.contains("Porto"))
        #expect(!copied.contains("Trip"))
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

    /// A create the copy no longer holds as an item: its type is in the write, and its words sit in that type's own
    /// fields.
    @Test func aRefusedCreateKeepsItsTextForATypeWhoseTextFieldIsNotBody() {
        let refusal = Refusal(reason: "invalid", message: "No.")
        let queue = [
            write(
                "c", .createItem, item: "n", verdict: .refused(refusal),
                body: [
                    "type": .string("app.recipe"),
                    "properties": .object(["name": .string("Soup"), "method": .string("  Boil.\r\n")]),
                ])
        ]
        let held = MarfaChanges.changes(
            of: [HeldWrite(id: "c", itemID: "n", standing: .refused)], in: queue, items: [:],
            fields: ["app.recipe": .init(title: "name", body: "method")])
        #expect(held[0].text == KeptText(title: "Soup", body: "  Boil.\r\n"))
        #expect(held[0].itemType == "app.recipe")
        #expect(held[0].itemTitle == "Soup")
        #expect(!held[0].canOpen)
    }

    @Test func aRefusedEditOfAnItemInTheCopyCanOpenIt() {
        let queue = [
            write(
                "w", verdict: .refused(Refusal(reason: "x")),
                body: ["properties": .object(["body": .string("mine")])])
        ]
        let held = changes(queue, standing: .refused)
        #expect(held[0].canOpen)
        #expect(held[0].text == KeptText(body: "mine"))
    }

    @Test func aWriteBlockedAfterAServerRestoreOrAnInstanceChangeCannotOpenOrGoAgain() {
        for reason in [BlockedReason.serverRestored, .instanceChanged] {
            let held = changes([write("w", verdict: .blocked(reason: reason))], standing: .blocked(reason))
            #expect(!held[0].canSendAgain)
            #expect(!held[0].canOpen)
        }
    }

    @Test func aChangeRecordsWhenItWasQueued() {
        let held = changes([write("w")], standing: .willSend)
        #expect(held[0].queuedAt == ISO8601DateFormatter().date(from: "2026-01-01T00:00:00Z"))
    }

    private func staleTapRig(verdict: Verdict?) async throws -> (MarfaChanges, RecordingKeeper, String, FakeCopy) {
        let fake = Fixtures.fake([Fixtures.item("a", title: "A")])
        fake.verdict = { _ in verdict }
        let queued = try await fake.copy.items.update("a", Edit(properties: ["title": .string("x")], baseVersion: 1))
        _ = try await fake.copy.queue.drain()
        let keeper = RecordingKeeper(copy: fake.copy)
        let sync = SyncStatus(copy: fake.copy, keeper: keeper)
        return (MarfaChanges(copy: fake.copy, keeper: keeper, sync: sync), keeper, queued.id, fake)
    }

    /// A tap on a row the queue has since answered, or one that cannot go again, releases nothing and sends nothing.
    @Test func aStaleSendAgainTapDoesNothing() async throws {
        for verdict in [Verdict.accepted, .refused(Refusal(reason: "x")), .blocked(reason: .credentialRefused)] {
            let (changes, keeper, id, _) = try await staleTapRig(verdict: verdict)
            await changes.sendAgain(id)
            #expect(keeper.writes == 0)
            #expect(keeper.sends == 0)
        }
        let (changes, keeper, _, _) = try await staleTapRig(verdict: .refused(Refusal(reason: "x")))
        await changes.sendAgain("gone")
        #expect(keeper.writes == 0)
    }

    /// Send Again releases the write in one write through the keeper, which sends it; the app sends nothing itself.
    @Test func sendAgainReleasesAWriteTheCopySetAsideThroughTheKeeper() async throws {
        let (changes, keeper, id, fake) = try await staleTapRig(verdict: .blocked(reason: .keySpent))
        fake.verdict = { _ in nil }
        await changes.sendAgain(id)
        #expect(keeper.writes == 1)
        #expect(keeper.sends == 0)
        let released = try await fake.copy.queue.all().first { $0.id == id }
        #expect(released?.verdict == nil)
    }

    private struct LookupFailed: Error {}

    /// Names are a courtesy: a lookup that fails leaves the changes in the list, with no name.
    @Test func aFailedNameLookupDoesNotHideTheHeldChanges() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", title: "A")])
        fake.verdict = { _ in .refused(Refusal(reason: "x")) }
        _ = try await fake.copy.items.update("a", Edit(properties: ["body": .string("x")], baseVersion: 1))
        _ = try await fake.copy.queue.drain()
        let keeper = driver(fake)
        let reading = MarfaChanges(
            copy: fake.copy, keeper: keeper, sync: SyncStatus(copy: fake.copy, keeper: keeper),
            readItems: { _ in throw LookupFailed() })
        let held = try await reading.heldChanges()
        #expect(held.count == 1)
        #expect(held[0].standing == .refused)
        #expect(held[0].itemTitle == nil)
        #expect(held[0].text == KeptText(body: "x"))
    }

    /// Each standing the driver gives is one row: waiting while the driver will send the write, and otherwise not
    /// taken, with why and with the text it carried.
    @Test(arguments: EveryStanding.cases)
    func eachStandingIsAWaitingOrANotTakenRow(_ standing: EveryStanding) throws {
        let queue = [write("w", verdict: standing.verdict, body: ["properties": .object(["body": .string("mine")])])]
        let row = try #require(changes(queue, standing: standing.standing).first)
        #expect(row.standing == (standing.willBeSent ? .waiting : .refused))
        #expect(row.reason == standing.reason)
        #expect(row.text == (standing.willBeSent ? nil : KeptText(body: "mine")))
    }
}
