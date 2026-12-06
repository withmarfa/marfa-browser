import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Testing

@testable import MarfaConnection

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
        prompt.windowAppeared()
        let asked = await asking(prompt)
        prompt.answer(.keepCopy)
        #expect(await asked.value == .keepCopy)
        #expect(prompt.question == nil)
    }

    @Test func aWindowThatClosesWithTheQuestionOpenAnswersStaySignedIn() async {
        let prompt = SignOutPrompt()
        prompt.windowAppeared()
        let asked = await asking(prompt)
        prompt.windowClosed()
        #expect(await asked.value == .stay)
        #expect(prompt.question == nil)
    }

    @Test func withNoWindowOpenTheQuestionIsAnsweredStaySignedInAtOnce() async {
        let prompt = SignOutPrompt()
        #expect(await prompt.ask(question) == .stay)
        #expect(prompt.question == nil)
    }

    @Test func aDismissalMeantForAnEarlierQuestionDoesNotAnswerALaterOne() async {
        let prompt = SignOutPrompt()
        prompt.windowAppeared()
        let first = await asking(prompt)
        let firstRound = prompt.round
        prompt.answer(.sendFirst)
        #expect(await first.value == .sendFirst)

        let second = await asking(prompt)
        prompt.dismiss(round: firstRound)
        #expect(prompt.question != nil)
        prompt.dismiss(round: prompt.round)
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
        prompt.windowAppeared()

        let first = Task { await connection.signOut(flushing: UnsavedText(), deciding: prompt.ask) }
        #expect(await eventually { prompt.question != nil })
        prompt.windowClosed()
        #expect(await first.value == .stayedSignedIn(.chose))

        prompt.windowAppeared()
        let second = Task { await connection.signOut(flushing: UnsavedText(), deciding: prompt.ask) }
        #expect(await eventually { prompt.question != nil })
        prompt.answer(.keepCopy)
        #expect(await second.value == .signedOut(kept: 1, discarded: 0))
    }
}
