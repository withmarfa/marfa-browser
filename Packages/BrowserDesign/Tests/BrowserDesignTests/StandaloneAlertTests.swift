import AppKit
import Testing

@testable import BrowserDesign

@MainActor
struct StandaloneAlertTests {
    @Test func theHandleEndsAnAlertWithTheAnswerItGivesWhileThePresenterStillWaits() async {
        let handle = StandaloneAlert.Handle()
        var presented = false
        let answer = Task {
            await StandaloneAlert.show(
                NSAlert(),
                presenter: { _ in
                    presented = true
                    try? await Task.sleep(for: .seconds(60))
                    return .alertFirstButtonReturn
                }, handle: handle)
        }
        while !presented { await Task.yield() }
        handle.end(with: .stop)
        #expect(await answer.value == .stop)
        #expect(handle.ended)
    }

    @Test func aPresentersAnswerWinsWhenTheHandleEndsAfterIt() async {
        let handle = StandaloneAlert.Handle()
        let answer = await StandaloneAlert.show(
            NSAlert(), presenter: { _ in .alertSecondButtonReturn }, handle: handle)
        handle.end(with: .stop)
        #expect(answer == .alertSecondButtonReturn)
    }
}
