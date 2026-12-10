import AppKit
import TestSupport
import Testing

@testable import BrowserDesign

@MainActor
struct StandaloneAlertTests {
    @Test func theHandleEndsAnAlertWithTheAnswerItGivesWhileThePresenterStillWaits() async throws {
        let handle = StandaloneAlert.Handle()
        var presented = false
        let unanswered = Gate()
        let answer = Task {
            await StandaloneAlert.show(
                NSAlert(),
                presenter: { _ in
                    presented = true
                    await unanswered.wait()
                    return .alertFirstButtonReturn
                }, handle: handle)
        }
        try await reach { presented }
        handle.end(with: .stop)
        #expect(await answer.value == .stop)
        #expect(handle.ended)
        unanswered.open()
    }

    @Test func aPresentersAnswerWinsWhenTheHandleEndsAfterIt() async {
        let handle = StandaloneAlert.Handle()
        let answer = await StandaloneAlert.show(
            NSAlert(), presenter: { _ in .alertSecondButtonReturn }, handle: handle)
        handle.end(with: .stop)
        #expect(answer == .alertSecondButtonReturn)
    }
}
