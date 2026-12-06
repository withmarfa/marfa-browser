import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Testing

@testable import MarfaConnection

/// What a prompt showed on its own, with no window to show it in.
@MainActor
private final class StandaloneRecord {
    var asked: [SignOutQuestion] = []
    var told: [String] = []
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

@MainActor
struct SignOutPromptTests {
    private let question = SignOutQuestion(writes: [
        HeldWrite(id: "w1", itemID: "a", kind: .updateItem, standing: .waiting)
    ])

    /// Starts asking `question` and returns once the prompt shows it.
    private func asking(_ prompt: SignOutPrompt) async -> Task<UnsentChoice, Never> {
        let question = question
        let task = Task { await prompt.ask(question) }
        #expect(await eventually { prompt.question != nil })
        return task
    }

    @Test func thePersonsChoiceReachesTheSignOut() async {
        let prompt = SignOutPrompt()
        let window = UUID()
        prompt.windowAppeared(window)
        let asked = await asking(prompt)
        #expect(prompt.holder == window)
        prompt.answer(.keepCopy)
        #expect(await asked.value == .keepCopy)
        #expect(prompt.question == nil)
        #expect(prompt.notice == nil)
    }

    @Test func theQuestionGoesToTheWindowActiveLast() async {
        let prompt = SignOutPrompt()
        let (first, second) = (UUID(), UUID())
        prompt.windowAppeared(first)
        prompt.windowAppeared(second)
        prompt.windowActivated(first)
        let asked = await asking(prompt)
        #expect(prompt.holder == first)
        prompt.answer(.stay)
        _ = await asked.value
    }

    @Test func closingTheWindowThatHoldsTheQuestionAnswersStaySignedInAndSaysSo() async {
        let prompt = SignOutPrompt()
        let (holder, other) = (UUID(), UUID())
        prompt.windowAppeared(other)
        prompt.windowAppeared(holder)
        let asked = await asking(prompt)
        prompt.windowClosed(holder)
        #expect(await asked.value == .stay)
        #expect(prompt.question == nil)
        #expect(prompt.notice?.contains("still signed in") == true)
        #expect(prompt.holder == other)
        prompt.dismissNotice()
        #expect(prompt.notice == nil)
    }

    @Test func closingAnotherWindowLeavesTheQuestionOpen() async {
        let prompt = SignOutPrompt()
        let (holder, other) = (UUID(), UUID())
        prompt.windowAppeared(other)
        prompt.windowAppeared(holder)
        let asked = await asking(prompt)
        prompt.windowClosed(other)
        #expect(prompt.question != nil)
        #expect(prompt.holder == holder)
        prompt.answer(.keepCopy)
        #expect(await asked.value == .keepCopy)
    }

    @Test func closingTheLastWindowWithTheQuestionOpenSaysSoOnItsOwn() async {
        let record = StandaloneRecord()
        let prompt = SignOutPrompt(standalone: record.standalone)
        let window = UUID()
        prompt.windowAppeared(window)
        let asked = await asking(prompt)
        prompt.windowClosed(window)
        #expect(await asked.value == .stay)
        #expect(record.told.count == 1)
        #expect(record.told.first?.contains("still signed in") == true)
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
        let prompt = SignOutPrompt()
        let (holder, other) = (UUID(), UUID())
        prompt.windowAppeared(other)
        prompt.windowAppeared(holder)
        let asked = await asking(prompt)
        prompt.dismiss(round: prompt.round, window: other)
        #expect(prompt.question != nil)
        prompt.dismiss(round: prompt.round, window: holder)
        #expect(await asked.value == .stay)
        #expect(prompt.notice == nil)
    }

    @Test func aDismissalMeantForAnEarlierQuestionDoesNotAnswerALaterOne() async {
        let prompt = SignOutPrompt()
        let window = UUID()
        prompt.windowAppeared(window)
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
                openCopy: { _, _ in fake.copy }, keeper: { _ in RecordingKeeper() }))
        await connection.open()
        let prompt = SignOutPrompt()
        let window = UUID()
        prompt.windowAppeared(window)

        let first = Task { await connection.signOut(flushing: UnsavedText(), deciding: prompt.ask) }
        #expect(await eventually { prompt.question != nil })
        prompt.windowClosed(window)
        #expect(await first.value == .stayedSignedIn(.chose))

        prompt.windowAppeared(UUID())
        let second = Task { await connection.signOut(flushing: UnsavedText(), deciding: prompt.ask) }
        #expect(await eventually { prompt.question != nil })
        prompt.answer(.keepCopy)
        #expect(await second.value == .signedOut(kept: 1, discarded: 0))
    }
}
