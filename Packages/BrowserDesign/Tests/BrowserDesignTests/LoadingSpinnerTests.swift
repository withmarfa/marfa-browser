import Testing

@testable import BrowserDesign

@MainActor struct LoadingSpinnerTests {
    @Test func theSpinnerWaitsThirtyHundredthsOfASecondBeforeShowing() {
        #expect(LoadingSpinner.delay == 0.3)
    }

    @Test func aWaitThatPassesShowsTheSpinner() async {
        #expect(await LoadingSpinner.waitsOut(0.01))
    }

    @Test func aReadThatEndsFirstCancelsTheWaitAndShowsNothing() async {
        let wait = Task { await LoadingSpinner.waitsOut(5) }
        wait.cancel()
        #expect(await wait.value == false)
    }
}
