import Foundation
import TestSupport
import Testing

@testable import BrowserCore

/// What a quit did, in the order it did it.
@MainActor
private final class Steps {
    var all: [String] = []

    func add(_ step: String) {
        all.append(step)
    }
}

/// A wait that ends only when the test opens it.
@MainActor
private final class Hold {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private(set) var waiters = 0

    func wait() async {
        guard !isOpen else { return }
        waiters += 1
        await withCheckedContinuation { waiting.append($0) }
    }

    func open() {
        isOpen = true
        for continuation in waiting { continuation.resume() }
        waiting = []
    }
}

/// A quit decision over `text`, with work on this Mac's programs and the two questions answered as a test says.
@MainActor
private struct Quit {
    let text: UnsavedText
    let steps = Steps()
    var workUnderWay = false
    var stopsWork = true
    var quitsAnyway = true
    var signOutRunning = false
    var holdWorkQuestion: Hold?

    init(text: UnsavedText = UnsavedText()) {
        self.text = text
    }

    func decision(reported: @escaping @MainActor (FlushReport) -> Void = { _ in }) -> QuitDecision {
        let (steps, text, workUnderWay, stopsWork, quitsAnyway, signOutRunning, hold) = (
            steps, text, workUnderWay, stopsWork, quitsAnyway, signOutRunning, holdWorkQuestion
        )
        return QuitDecision(
            text: text,
            flush: {
                steps.add("flush")
                return await text.flushAll(reportShown: true)
            },
            signOutIsRunning: { signOutRunning },
            work: QuitDecision.Work(
                isUnderWay: { workUnderWay },
                askToStop: {
                    steps.add("ask to stop work")
                    await hold?.wait()
                    return stopsWork
                },
                stop: { steps.add("stop work") }),
            askQuitAnyway: { report in
                steps.add("ask quit anyway")
                reported(report)
                return quitsAnyway
            })
    }
}

@MainActor
struct QuitDecisionTests {
    /// A quit saves every registered field, such as an item window's, whichever window registered it.
    @Test func aQuitFlushesEveryRegisteredField() async {
        let text = UnsavedText()
        var flushes = 0
        _ = text.register("Item title") { @MainActor in
            flushes += 1
            return .kept
        }
        let quit = Quit(text: text)
        let decision = quit.decision()

        #expect(decision.start())
        #expect(await decision.decide())

        #expect(flushes == 1)
        #expect(quit.steps.all == ["flush", "stop work"])
        #expect(decision.isDecided)
    }

    @Test func theProgramsQuestionComesBeforeTheTextIsFlushed() async {
        let text = UnsavedText()
        _ = text.register("Note") { @MainActor in .failed(reason: "Refused.") }
        var quit = Quit(text: text)
        quit.workUnderWay = true
        let decision = quit.decision()

        #expect(decision.start())
        #expect(await decision.decide())

        #expect(quit.steps.all == ["ask to stop work", "flush", "ask quit anyway", "stop work"])
    }

    @Test func dontQuitAtTheProgramsQuestionSavesNothingAndLeavesTheWorkRunning() async {
        let text = UnsavedText()
        var flushes = 0
        var stopped = 0
        _ = text.register(
            "Note",
            flush: { @MainActor in
                flushes += 1
                return .kept
            }, quitStopped: { stopped += 1 })
        var quit = Quit(text: text)
        quit.workUnderWay = true
        quit.stopsWork = false
        let decision = quit.decision()
        var answers: [Bool] = []

        #expect(decision.start { answers.append($0) })
        #expect(await decision.decide() == false)

        #expect(quit.steps.all == ["ask to stop work"])
        #expect(flushes == 0)
        #expect(stopped == 1)
        #expect(answers == [false])
        #expect(!text.quitting)
        #expect(!decision.isDecided)
    }

    @Test func dontQuitAtTheQuitAnywayQuestionLeavesTheWorkRunningAndAcknowledgesNothing() async {
        let text = UnsavedText()
        var wentAhead = 0
        var stopped = 0
        _ = text.register(
            "Note", flush: { @MainActor in .failed(reason: "Refused.") }, wentAhead: { wentAhead += 1 },
            quitStopped: { stopped += 1 })
        var quit = Quit(text: text)
        quit.workUnderWay = true
        quit.quitsAnyway = false
        let decision = quit.decision()

        #expect(decision.start())
        #expect(await decision.decide() == false)

        #expect(quit.steps.all == ["ask to stop work", "flush", "ask quit anyway"])
        #expect(wentAhead == 0)
        #expect(stopped == 1)
        #expect(!text.quitting)
        #expect(!decision.isDecided)
    }

    @Test func quitAnywayAcknowledgesWhatTheAlertListedAndStopsTheWork() async {
        let text = UnsavedText()
        var wentAhead = 0
        var stopped = 0
        _ = text.register(
            "Note", flush: { @MainActor in .failed(reason: "Refused.") }, wentAhead: { wentAhead += 1 },
            quitStopped: { stopped += 1 })
        let quit = Quit(text: text)
        let decision = quit.decision()

        #expect(decision.start())
        #expect(await decision.decide())

        #expect(wentAhead == 1)
        #expect(stopped == 0)
        #expect(quit.steps.all.last == "stop work")
        #expect(text.quitting)
        #expect(decision.isDecided)
    }

    @Test func aQuitWithEveryFieldKeptAsksNothing() async {
        let text = UnsavedText()
        _ = text.register("Note") { @MainActor in .kept }
        let quit = Quit(text: text)
        let decision = quit.decision()

        #expect(decision.start())
        #expect(await decision.decide())

        #expect(!quit.steps.all.contains("ask quit anyway"))
    }

    @Test func aFieldThatCannotKeepItsTextIsInTheReportTheQuestionShows() async {
        let text = UnsavedText()
        _ = text.register("Kept") { @MainActor in .kept }
        _ = text.register("Item title") { @MainActor in .failed(reason: "The Marfa refused it.") }
        let quit = Quit(text: text)
        var shown: [FlushReport] = []
        let decision = quit.decision { shown.append($0) }

        #expect(decision.start())
        #expect(await decision.decide())

        #expect(shown == [FlushReport(failures: [.init(name: "Item title", reason: "The Marfa refused it.")])])
    }

    @Test(.timeLimit(.minutes(1)))
    func aFieldWhoseSaveNeverAnswersIsReportedAndTheQuitStillEnds() async {
        let text = UnsavedText(timeout: .milliseconds(100))
        let never = Hold()
        _ = text.register("Item text") { @MainActor in
            await never.wait()
            return .kept
        }
        let quit = Quit(text: text)
        var shown: [FlushReport] = []
        let decision = quit.decision { shown.append($0) }

        #expect(decision.start())
        #expect(await decision.decide())

        #expect(shown.first?.failures.map(\.name) == ["Item text"])
        #expect(shown.first?.canProceed == false)
        never.open()
    }

    @Test(.timeLimit(.minutes(1)))
    func aSecondQuitWhileOneIsDecidingIsRefusedAndHearsTheFirstQuitsAnswer() async throws {
        let hold = Hold()
        var quit = Quit()
        quit.workUnderWay = true
        quit.holdWorkQuestion = hold
        let decision = quit.decision()
        var answers: [String] = []

        #expect(decision.start { answers.append("first \($0)") })
        let first = Task { await decision.decide() }
        try await reach { hold.waiters > 0 }
        #expect(decision.isDeciding)

        #expect(decision.start { answers.append("second \($0)") } == false)
        #expect(await decision.decide() == false)
        #expect(decision.unstartedQuit() == .cancel)
        #expect(answers.isEmpty)

        hold.open()
        #expect(await first.value)
        #expect(quit.steps.all.filter { $0 == "ask to stop work" }.count == 1)
        decision.ended()
        #expect(answers == ["first true", "second true"])
    }

    /// Sparkle's Install and Relaunch quits the app with a quit Apple Event from its own process, and its Retry sends
    /// another one after Don't Quit: each is a quit of its own that asks once.
    @Test func aQuitAskedAgainAfterDontQuitAsksOnceMoreAndQuits() async {
        let text = UnsavedText()
        var wentAhead = 0
        _ = text.register(
            "Note", flush: { @MainActor in .failed(reason: "Refused.") }, wentAhead: { wentAhead += 1 })
        let questions = Steps()
        let decision = QuitDecision(
            text: text, flush: { await text.flushAll(reportShown: true) }, signOutIsRunning: { false },
            work: QuitDecision.Work(isUnderWay: { false }, askToStop: { true }, stop: {}),
            askQuitAnyway: { _ in
                let quitsAnyway = !questions.all.isEmpty
                questions.add(quitsAnyway ? "Quit Anyway" : "Don't Quit")
                return quitsAnyway
            })
        var answers: [Bool] = []

        #expect(decision.start { answers.append($0) })
        #expect(await decision.decide() == false)
        #expect(answers == [false])
        #expect(!text.quitting)

        #expect(decision.start { answers.append($0) })
        #expect(await decision.decide())
        decision.ended()

        #expect(questions.all == ["Don't Quit", "Quit Anyway"])
        #expect(answers == [false, true])
        #expect(wentAhead == 1)
    }

    @Test func aQuitWithNothingPendingAsksNothingAndQuits() async {
        let quit = Quit()
        let decision = quit.decision()
        var answers: [Bool] = []

        #expect(decision.start { answers.append($0) })
        #expect(await decision.decide())
        decision.ended()

        #expect(quit.steps.all == ["flush", "stop work"])
        #expect(answers == [true])
    }

    @Test func aQuitTheAppDidNotStartQuitsAtOnceWhenNothingIsPending() {
        let quit = Quit()
        let decision = quit.decision()

        #expect(decision.unstartedQuit() == .now)
        #expect(!quit.text.quitting)
    }

    @Test func aQuitTheAppDidNotStartAsksFirstWhenAFieldIsRegistered() async {
        let text = UnsavedText()
        var flushes = 0
        _ = text.register("Item title") { @MainActor in
            flushes += 1
            return .kept
        }
        let decision = Quit(text: text).decision()

        #expect(decision.unstartedQuit() == .later)
        #expect(text.quitting)
        #expect(await decision.decide())
        #expect(flushes == 1)
    }

    @Test func aQuitTheAppDidNotStartAsksFirstWhileASignOutRuns() {
        var quit = Quit()
        quit.signOutRunning = true

        #expect(quit.decision().unstartedQuit() == .later)
    }

    @Test func aQuitTheAppDidNotStartAsksFirstWhileWorkIsUnderWay() {
        var quit = Quit()
        quit.workUnderWay = true

        #expect(quit.decision().unstartedQuit() == .later)
    }

    @Test func aQuitTheAppDidNotStartAfterTheAppDecidedQuitsAtOnce() async {
        let text = UnsavedText()
        _ = text.register("Note") { @MainActor in .kept }
        let decision = Quit(text: text).decision()

        #expect(decision.start())
        #expect(await decision.decide())

        #expect(decision.unstartedQuit() == .now)
    }

    @Test func aQuitStoppedAfterItWasDecidedAnswersNoAndAsksAgainNextTime() async {
        let text = UnsavedText()
        var stopped = 0
        _ = text.register("Note", flush: { @MainActor in .kept }, quitStopped: { stopped += 1 })
        let decision = Quit(text: text).decision()
        var answers: [Bool] = []

        #expect(decision.start { answers.append($0) })
        #expect(await decision.decide())
        decision.terminateReturned()

        #expect(answers == [false])
        #expect(stopped == 1)
        #expect(!decision.isDecided)
        #expect(!text.quitting)
        #expect(decision.unstartedQuit() == .later)
    }
}
