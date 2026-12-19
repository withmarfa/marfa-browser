import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import TestSupport
import Testing

@testable import MarfaConnection

extension SignOutPrompt {
    /// Closes `window` as the window's view does: ``windows`` drops it, then the prompt moves what it held.
    func closeWindow(_ window: UUID) {
        windows.closed(window)
        windowClosed(window)
    }
}

/// What a prompt showed on its own, with no window to show it in.
@MainActor
private final class StandaloneRecord {
    var asked: [SignOutQuestion] = []
    var told: [SignOutPrompt.Notice] = []
    var answer = UnsentChoice.keepCopy

    var standalone: SignOutPrompt.Standalone {
        SignOutPrompt.Standalone(
            ask: { question in
                self.asked.append(question)
                return self.answer
            },
            tell: { self.told.append($0) })
    }
}

/// An alert of its own that stays up until the test or the prompt ends it.
@MainActor
final class OpenAlert {
    var shown = false
    var ended = 0
    private var waiting: CheckedContinuation<UnsentChoice, Never>?

    var standalone: SignOutPrompt.Standalone {
        SignOutPrompt.Standalone(
            ask: { _ in
                self.shown = true
                return await withCheckedContinuation { self.waiting = $0 }
            },
            tell: { _ in },
            end: {
                self.ended += 1
                self.waiting?.resume(returning: .stay)
                self.waiting = nil
            })
    }

    func answer(_ choice: UnsentChoice) {
        waiting?.resume(returning: choice)
        waiting = nil
    }
}

@MainActor
struct SignOutPromptTests {
    private let question = SignOutQuestion(writes: [
        HeldWrite(id: "w1", itemID: "a", standing: .willSend)
    ])

    /// Starts asking `question` and returns once the prompt shows it.
    private func asking(_ prompt: SignOutPrompt) async -> Task<UnsentChoice, Never> {
        let question = question
        let task = Task { await prompt.ask(question) }
        #expect(await eventually { prompt.question != nil })
        return task
    }

    @Test func thePersonsChoiceReachesTheSignOut() async {
        let prompt = SignOutPrompt(standalone: StandaloneRecord().standalone)
        let window = UUID()
        prompt.windows.appeared(window, active: true)
        let asked = await asking(prompt)
        #expect(prompt.holder == window)
        prompt.answer(.keepCopy)
        #expect(await asked.value == .keepCopy)
        #expect(prompt.question == nil)
        #expect(prompt.notice == nil)
    }

    @Test func closingTheWindowThatHoldsTheQuestionAnswersStaySignedInAndSaysSo() async {
        let prompt = SignOutPrompt(standalone: StandaloneRecord().standalone)
        let (holder, other) = (UUID(), UUID())
        prompt.windows.appeared(other, active: true)
        prompt.windows.appeared(holder, active: true)
        let asked = await asking(prompt)
        prompt.closeWindow(holder)
        #expect(await asked.value == .stay)
        #expect(prompt.question == nil)
        #expect(prompt.notice?.message.contains("still signed in") == true)
        #expect(prompt.holder == other)
        prompt.dismissNotice()
        #expect(prompt.notice == nil)
    }

    @Test func closingAnotherWindowLeavesTheQuestionOpen() async {
        let prompt = SignOutPrompt(standalone: StandaloneRecord().standalone)
        let (holder, other) = (UUID(), UUID())
        prompt.windows.appeared(other, active: true)
        prompt.windows.appeared(holder, active: true)
        let asked = await asking(prompt)
        prompt.closeWindow(other)
        #expect(prompt.question != nil)
        #expect(prompt.holder == holder)
        prompt.answer(.keepCopy)
        #expect(await asked.value == .keepCopy)
    }

    @Test func closingTheLastWindowWithTheQuestionOpenSaysSoOnItsOwn() async {
        let record = StandaloneRecord()
        let prompt = SignOutPrompt(standalone: record.standalone)
        let window = UUID()
        prompt.windows.appeared(window, active: true)
        let asked = await asking(prompt)
        prompt.closeWindow(window)
        #expect(await asked.value == .stay)
        #expect(record.told.count == 1)
        #expect(record.told.first?.message.contains("still signed in") == true)
        #expect(prompt.notice == nil)
    }

    @Test func withNoWindowOpenTheQuestionIsAskedOnItsOwn() async {
        let record = StandaloneRecord()
        let prompt = SignOutPrompt(standalone: record.standalone)
        #expect(await prompt.ask(question) == .keepCopy)
        #expect(record.asked == [question])
        #expect(prompt.question == nil)
    }

    @Test func aDismissalFromAWindowThatDoesNotHoldTheQuestionIsIgnored() async {
        let prompt = SignOutPrompt(standalone: StandaloneRecord().standalone)
        let (holder, other) = (UUID(), UUID())
        prompt.windows.appeared(other, active: true)
        prompt.windows.appeared(holder, active: true)
        let asked = await asking(prompt)
        prompt.dismiss(round: prompt.round, window: other)
        #expect(prompt.question != nil)
        prompt.dismiss(round: prompt.round, window: holder)
        #expect(await asked.value == .stay)
        #expect(prompt.notice == nil)
    }

    @Test func aDismissalMeantForAnEarlierQuestionDoesNotAnswerALaterOne() async {
        let prompt = SignOutPrompt(standalone: StandaloneRecord().standalone)
        let window = UUID()
        prompt.windows.appeared(window, active: true)
        let first = await asking(prompt)
        let firstRound = prompt.round
        prompt.answer(.sendFirst)
        #expect(await first.value == .sendFirst)

        let second = await asking(prompt)
        prompt.dismiss(round: firstRound, window: window)
        #expect(prompt.question != nil)
        prompt.dismiss(round: prompt.round, window: window)
        #expect(await second.value == .stay)
    }

    @Test func aSignOutThatFailedSaysSoInTheWindowActiveLast() {
        let record = StandaloneRecord()
        let prompt = SignOutPrompt(standalone: record.standalone)
        let (first, second) = (UUID(), UUID())
        prompt.windows.appeared(first, active: true)
        prompt.windows.appeared(second, active: true)
        prompt.finished(.stayedSignedIn(.failed("The Marfa could not be reached.")))
        #expect(prompt.notice?.message == "You are still signed in. The Marfa could not be reached.")
        #expect(prompt.holder == second)
        prompt.windows.activated(first)
        #expect(prompt.holder == second)
        prompt.dismissNotice()
        #expect(prompt.notice == nil)
        #expect(prompt.holder == first)
        #expect(record.told.isEmpty)
    }

    @Test func aSignOutThatFailedWithNoWindowOpenSaysSoOnItsOwn() {
        let record = StandaloneRecord()
        let prompt = SignOutPrompt(standalone: record.standalone)
        prompt.finished(.stayedSignedIn(.failed("The Marfa could not be reached.")))
        #expect(record.told.map(\.message) == ["You are still signed in. The Marfa could not be reached."])
        #expect(prompt.notice == nil)
    }

    @Test func textThatCouldNotBeSavedIsNamedInTheNotice() {
        let prompt = SignOutPrompt(standalone: StandaloneRecord().standalone)
        prompt.windows.appeared(UUID(), active: true)
        let report = FlushReport(failures: [FlushReport.Failure(name: "Note", reason: "The disk is full.")])
        prompt.finished(.stayedSignedIn(.textNotKept(report)))
        #expect(
            prompt.notice?.message
                == "Some text could not be saved, so you are still signed in.\nNote: The disk is full.")
    }

    @Test func choosingToStaySaysNothing() {
        let record = StandaloneRecord()
        let prompt = SignOutPrompt(standalone: record.standalone)
        prompt.finished(.stayedSignedIn(.chose))
        prompt.windows.appeared(UUID(), active: true)
        prompt.finished(.stayedSignedIn(.chose))
        #expect(record.told.isEmpty)
        #expect(prompt.notice == nil)
    }

    @Test func aSignOutThatLeftADiscardedCreateOnTheMarfaNamesIt() {
        let record = StandaloneRecord()
        let prompt = SignOutPrompt(standalone: record.standalone)
        prompt.finished(.signedOut(kept: 0, discarded: 1, reached: [ReachedItem(title: "Groceries")]))
        #expect(record.told.count == 1)
        #expect(record.told.first?.message.contains("\u{201C}Groceries\u{201D}") == true)
        #expect(record.told.first?.message.contains("reached your Marfa") == true)
    }

    @Test func aSignOutThatConfirmedWithNothingKeptSaysNothing() {
        let record = StandaloneRecord()
        let prompt = SignOutPrompt(standalone: record.standalone)
        prompt.finished(.signedOut(kept: 0, discarded: 0, endedAtMarfa: true))
        #expect(record.told.isEmpty)
    }

    @Test func aSignOutTheMarfaDidNotConfirmSaysWhereToRemoveTheSignIn() {
        let record = StandaloneRecord()
        let prompt = SignOutPrompt(standalone: record.standalone)
        prompt.finished(.signedOut(kept: 0, discarded: 0, endedAtMarfa: false))
        #expect(record.told.map(\.title) == ["Signed Out"])
        #expect(
            record.told.first?.message
                == "Your Marfa did not confirm that it ended this sign-in, so it may still list it. To remove it, sign in again, then open Sign-Ins in Your Marfa."
        )
    }

    @Test func oneKeptChangeSaysItSendsWhenYouSignInAgain() {
        let record = StandaloneRecord()
        let prompt = SignOutPrompt(standalone: record.standalone)
        prompt.finished(.signedOut(kept: 1, discarded: 0))
        #expect(record.told.map(\.title) == ["Signed Out"])
        #expect(
            record.told.first?.message
                == "One change stays on this Mac. If it can still be sent, it goes when you sign in to this Marfa again."
        )
    }

    @Test func severalKeptChangesAreCounted() {
        let record = StandaloneRecord()
        let prompt = SignOutPrompt(standalone: record.standalone)
        prompt.finished(.signedOut(kept: 3, discarded: 0))
        #expect(
            record.told.first?.message
                == "3 changes stay on this Mac. The ones that can still be sent go when you sign in to this Marfa again."
        )
    }

    @Test func keptChangesAndAnUnconfirmedSignInAreToldTogetherInOneNotice() {
        let record = StandaloneRecord()
        let prompt = SignOutPrompt(standalone: record.standalone)
        prompt.finished(.signedOut(kept: 2, discarded: 0, endedAtMarfa: false))
        #expect(record.told.count == 1)
        #expect(
            record.told.first?.message
                == "2 changes stay on this Mac. The ones that can still be sent go when you sign in to this Marfa again.\n\nYour Marfa did not confirm that it ended this sign-in, so it may still list it. To remove it, sign in again, then open Sign-Ins in Your Marfa."
        )
    }

    @Test func aKeptChangeAndAReachedItemAreToldTogether() {
        let record = StandaloneRecord()
        let prompt = SignOutPrompt(standalone: record.standalone)
        prompt.finished(.signedOut(kept: 1, discarded: 1, reached: [ReachedItem(title: "Groceries")]))
        let lines = record.told.first?.message.components(separatedBy: "\n\n") ?? []
        #expect(lines.count == 2)
        #expect(lines.first?.hasPrefix("One change stays") == true)
        #expect(lines.last?.contains("\u{201C}Groceries\u{201D}") == true)
    }

    @Test func eachKindOfNoticeCarriesItsOwnTitle() {
        let record = StandaloneRecord()
        let prompt = SignOutPrompt(standalone: record.standalone)
        prompt.finished(.stayedSignedIn(.failed("No network.")))
        let report = FlushReport(failures: [FlushReport.Failure(name: "Note", reason: "The disk is full.")])
        prompt.finished(.stayedSignedIn(.textNotKept(report)))
        prompt.finished(.signedOut(kept: 0, discarded: 1, reached: [ReachedItem(title: "Groceries")]))
        #expect(record.told.map(\.title) == ["Not Signed Out", "Not Signed Out", "Signed Out"])
    }

    @Test func aWindowClosedOverTheQuestionIsTitledNotSignedOut() async {
        let record = StandaloneRecord()
        let prompt = SignOutPrompt(standalone: record.standalone)
        let window = UUID()
        prompt.windows.appeared(window, active: true)
        let asked = await asking(prompt)
        prompt.closeWindow(window)
        #expect(await asked.value == .stay)
        #expect(record.told.first?.title == "Not Signed Out")
    }

    @Test func aReachedNoticeInAWindowIsTitledSignedOut() {
        let prompt = SignOutPrompt(standalone: StandaloneRecord().standalone)
        prompt.windows.appeared(UUID(), active: true)
        prompt.finished(.signedOut(kept: 0, discarded: 1, reached: [ReachedItem(title: "Groceries")]))
        #expect(prompt.notice?.title == "Signed Out")
    }

    @Test func severalDiscardedCreatesOnTheMarfaAreAllNamed() {
        let record = StandaloneRecord()
        let prompt = SignOutPrompt(standalone: record.standalone)
        let reached = [ReachedItem(title: "One"), ReachedItem(title: "")]
        prompt.finished(.signedOut(kept: 0, discarded: 2, reached: reached))
        let told = record.told.first?.message ?? ""
        #expect(told.contains("\u{201C}One\u{201D}"))
        #expect(told.contains("Untitled"))
    }

    @Test func closingTheWindowThatShowsANoticeMovesItToAnotherWindowOrItsOwnAlert() {
        let record = StandaloneRecord()
        let prompt = SignOutPrompt(standalone: record.standalone)
        let (first, second) = (UUID(), UUID())
        prompt.windows.appeared(first, active: true)
        prompt.windows.appeared(second, active: true)
        prompt.finished(.stayedSignedIn(.failed("No network.")))
        prompt.closeWindow(second)
        #expect(prompt.notice?.message == "You are still signed in. No network.")
        #expect(prompt.holder == first)
        prompt.closeWindow(first)
        #expect(prompt.notice == nil)
        #expect(record.told.map(\.message) == ["You are still signed in. No network."])
    }

    @Test func aNewQuestionClearsANoticeStillShowing() async {
        let prompt = SignOutPrompt(standalone: StandaloneRecord().standalone)
        prompt.windows.appeared(UUID(), active: true)
        prompt.finished(.stayedSignedIn(.failed("No network.")))
        let asked = await asking(prompt)
        #expect(prompt.notice == nil)
        prompt.answer(.stay)
        #expect(await asked.value == .stay)
    }

    @Test func aSignOutWhoseWindowClosedEndsSignedInAndCanBeTriedAgain() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", title: "A")])
        fake.verdict = { _ in nil }
        _ = try await fake.copy.items.update("a", Edit(properties: ["title": .string("typed")], baseVersion: 1))
        let connection = Connection(
            address: try #require(URL(string: "https://marfa.example.com")), method: .key("a-key"),
            stores: StoreLocation(
                root: FileManager.default.temporaryDirectory.appending(path: "prompt-tests-\(UUID().uuidString)")),
            services: Connection.Services(
                describe: { _ in
                    InstanceDescription(
                        name: "Home", version: "0.0.1", instanceId: "0b8a1c2e-5d3f-4a6b-9c7d-1e2f3a4b5c6d",
                        contract: 1, features: [])
                },
                openCopy: { _, _ in fake.copy }))
        await connection.open()
        let prompt = SignOutPrompt(standalone: StandaloneRecord().standalone)
        let window = UUID()
        prompt.windows.appeared(window, active: true)

        let first = Task { await connection.signOut(flushing: UnsavedText(), deciding: prompt.ask) }
        #expect(await eventually { prompt.question != nil })
        prompt.closeWindow(window)
        #expect(await first.value == .stayedSignedIn(.chose))

        prompt.windows.appeared(UUID(), active: true)
        let second = Task { await connection.signOut(flushing: UnsavedText(), deciding: prompt.ask) }
        #expect(await eventually { prompt.question != nil })
        prompt.answer(.keepCopy)
        // A stand-in copy has no store on disk, where the driver counts what is kept.
        #expect(await second.value == .signedOut(kept: 0, discarded: 0))
        #expect(connection.opened == nil)
    }

    @Test func answeringStayEndsTheAlertOfItsOwn() async {
        let alert = OpenAlert()
        let prompt = SignOutPrompt(standalone: alert.standalone)
        let question = question
        let asked = Task { await prompt.ask(question) }
        #expect(await eventually { alert.shown })
        prompt.answer(.stay)
        #expect(await asked.value == .stay)
        #expect(alert.ended == 1)
    }

    @Test func thePersonsAnswerInTheAlertOfItsOwnReachesTheSignOut() async {
        let alert = OpenAlert()
        let prompt = SignOutPrompt(standalone: alert.standalone)
        let question = question
        let asked = Task { await prompt.ask(question) }
        #expect(await eventually { alert.shown })
        alert.answer(.keepCopy)
        #expect(await asked.value == .keepCopy)
    }
}
