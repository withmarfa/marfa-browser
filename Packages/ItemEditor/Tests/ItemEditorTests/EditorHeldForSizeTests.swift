import BrowserCore
import Foundation
import TestSupport
import Testing

@testable import ItemEditor

/// A save the working copy holds because its request would be over the Marfa's limit keeps the text, says why, and is
/// sent once the text is shorter.
///
/// The fake counts the UTF-8 bytes of a body against the limit, as the Marfa counts the request, so text whose
/// characters are fewer than the limit can still be over it.
@MainActor
struct EditorHeldForSizeTests {
    private static let limit = 1_000
    private let why = "The text is too large to send. Shorten it to save it."

    /// 600 characters of two bytes each: under the limit by characters, over it by bytes.
    private let twoByteOver = String(repeating: "é", count: 600)
    private let twoByteUnder = String(repeating: "é", count: 400)

    private func sized() -> FakeDocument {
        let document = FakeDocument(item(body: ""))
        document.sizeLimit = Self.limit
        return document
    }

    @Test func textOverTheLimitByBytesButNotByCharactersIsHeldAndSentOnceShorter() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = sized()
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()

        editor.bodyEdited(twoByteOver)
        await editor.save()
        let notice = try #require(editor.notices.first)
        #expect(twoByteOver.count < Self.limit)
        #expect(notice.kind == .held)
        #expect(notice.reason == .stated(why))
        #expect(sameBytes(editor.body, twoByteOver), "The text stays where it was typed.")
        #expect(sameBytes(scratch.texts.first, twoByteOver), "The text is also in a file.")
        #expect(document.current?.body == "", "The Marfa holds what it held before.")

        editor.bodyEdited(twoByteUnder)
        await editor.save()
        #expect(sameBytes(document.current?.body, twoByteUnder), "The shorter text is sent.")
        #expect(editor.notices.isEmpty, "The held state clears when the smaller save is accepted.")
        #expect(scratch.texts.isEmpty)
    }

    @Test func textOfTheSameLengthInOneByteCharactersIsSentAtOnce() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = sized()
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()

        editor.bodyEdited(String(repeating: "e", count: 600))
        await editor.save()
        #expect(document.current?.body?.count == 600)
        #expect(editor.notices.isEmpty)
    }

    @Test func typingAfterAHeldSaveHoldsTheNewestTextAndSendsOnlyThat() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = sized()
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()

        editor.bodyEdited(twoByteOver)
        await editor.save()
        let newer = twoByteOver + " and more"
        editor.bodyEdited(newer)
        await editor.save()
        #expect(editor.notices.map(\.kind) == [.held], "One notice, for the newest text.")
        #expect(scratch.texts.count == 1)
        #expect(sameBytes(scratch.texts.first, newer), "Nothing older is kept beside it.")

        let shorter = twoByteUnder + " and more"
        editor.bodyEdited(shorter)
        await editor.save()
        #expect(sameBytes(document.current?.body, shorter), "The newest text wins.")
        #expect(editor.notices.isEmpty)
        #expect(scratch.texts.isEmpty)
        #expect(document.saves.map(\.edit.body) == [twoByteOver, newer, shorter], "Each text was sent once, in order.")
    }

    @Test func aQuitWhileASaveIsHeldKeepsTheTextAndSaysWhere() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = sized()
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()

        editor.bodyEdited(twoByteOver)
        await editor.save()

        let quit = await unsaved.flushAll(reportShown: true)
        let file = try #require(scratch.files.first)
        #expect(sameBytes(scratch.texts.first, twoByteOver), "The text is in a file.")
        #expect(!quit.canProceed, "A quit asks, since the text is not in the Marfa.")
        let failure = try #require(quit.failures.first)
        #expect(failure.reason.contains(why), "It says why.")
        #expect(failure.reason.contains(file.path), "It names the file.")
        #expect(document.saves.count == 1, "The held text is not sent again.")
    }

    @Test func closingTheWindowWhileASaveIsHeldKeepsTheTextAndTellsThePerson() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = sized()
        let unsaved = UnsavedText()
        let told = EditorClosingTests.Told()
        let model = ClosingEditor(document, unsaved, scratch.rescue, told.reporting)
        await model.start()
        model.session.bodyEdited(twoByteOver)

        await model.close()

        let report = try #require(told.reports.first, "The person is told as the window closes.")
        let file = try #require(scratch.files.first)
        #expect(told.reports.count == 1)
        #expect(report.failures.first?.reason.contains(why) == true, "It says why.")
        #expect(report.failures.first?.reason.contains(file.path) == true, "It names the file.")
        #expect(report.files == [file])
        #expect(sameBytes(scratch.texts.first, twoByteOver))
        #expect(document.current?.body == "")
    }

    /// A save queued past the patience, a newer save held at once, then the older save's answer: held too.
    @Test func anOlderSaveHeldAfterANewerOneNeverReplacesTheNewerTextInItsFile() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = sized()
        document.answer = .queued
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()

        editor.bodyEdited(twoByteOver)
        await editor.save()
        document.answer = .server
        let newer = twoByteOver + " and more"
        editor.bodyEdited(newer)
        await editor.save()
        #expect(sameBytes(scratch.texts.first, newer))

        let older = DocumentEdit(body: twoByteOver)
        document.settle(SaveSettlement(edit: older, outcome: .held(UnsentEdit(edit: older, reason: why))))
        #expect(await eventually { document.handledSettlements == 1 })
        #expect(scratch.texts.count == 1)
        #expect(sameBytes(scratch.texts.first, newer), "The file holds the newest text, never the older one.")
        #expect(editor.notices.count == 1)
        #expect(editor.notices.first.map { sameBytes($0.unsent?.body, newer) } == true)
        #expect(sameBytes(editor.body, newer))
    }

    @Test func twoHeldAnswersInTurnLeaveTheNewestTextInItsFile() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = sized()
        document.answer = .queued
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()

        let newer = twoByteOver + " and more"
        editor.bodyEdited(twoByteOver)
        await editor.save()
        editor.bodyEdited(newer)
        await editor.save()

        // The newer answer arrives first, then the older one.
        for body in [newer, twoByteOver] {
            let edit = DocumentEdit(body: body)
            document.settle(SaveSettlement(edit: edit, outcome: .held(UnsentEdit(edit: edit, reason: why))))
        }
        #expect(await eventually { document.handledSettlements == 2 })
        #expect(editor.notices.map(\.kind) == [.held])
        #expect(scratch.texts.count == 1)
        #expect(sameBytes(scratch.texts.first, newer), "The older answer does not replace the newer text's file.")
        #expect(editor.notices.first.map { sameBytes($0.unsent?.body, newer) } == true)
    }

    @Test func goingOfflineWithAQueuedSaveThatTheCopyThenHoldsKeepsTheTextAndSaysWhy() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = sized()
        document.answer = .queued
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()

        editor.bodyEdited(twoByteOver)
        await editor.save()
        #expect(editor.notices.isEmpty, "A queued save is not yet held.")

        let edit = DocumentEdit(body: twoByteOver)
        document.settle(SaveSettlement(edit: edit, outcome: .held(UnsentEdit(edit: edit, reason: why))))
        #expect(await eventually { editor.notices.map(\.kind) == [.held] })
        #expect(sameBytes(editor.body, twoByteOver))
        #expect(sameBytes(scratch.texts.first, twoByteOver))

        document.answer = .server
        editor.bodyEdited(twoByteUnder)
        await editor.save()
        #expect(sameBytes(document.current?.body, twoByteUnder))
        #expect(await eventually { editor.notices.isEmpty })
        #expect(await eventually { scratch.texts.isEmpty })
    }
}
