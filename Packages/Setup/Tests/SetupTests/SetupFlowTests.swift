import CoreGraphics
import Foundation
import Marfa
import MarfaInstall
import TestSupport
import Testing

@testable import Setup

@MainActor
@Suite struct SetupFlowTests {
    // MARK: The address

    nonisolated static let refusals: [(AddressCheck, String, Bool)] = [
        (.claimNeedsAddress, Words.refusalNoAddressYet.string, true),
        (
            .otherAddress(URL(string: "http://localhost:8600") ?? URL(filePath: "/"), hasOwner: true),
            Words.refusalOtherAddress("localhost:8600"), true
        ),
        (.tooOld(served: "0.0.129", oldest: "0.0.130"), Words.refusalTooOld("0.0.129", oldest: "0.0.130"), true),
        (.tooNew(served: 9), Words.refusalTooNew("Marfa Browser"), false),
        (.ownerUnknown, Words.refusalOwnerUnknown.string, false),
        (.notMarfa(reason: "It answered with a web page."), Words.refusalNoMarfa("Marfa Browser"), true),
        (.unreachable(.init(URLError(.cannotFindHost))), Words.refusalNoMarfa("Marfa Browser"), true),
        (.unreachable(.init(URLError(.notConnectedToInternet))), Words.refusalCantReach.string, false),
        (.unreachable(.init(URLError(.timedOut))), Words.refusalCantReach.string, false),
        (.unreachable(.init(URLError(.cannotConnectToHost))), Words.refusalCantReach.string, false),
        (.unreachable(.init(URLError(.serverCertificateUntrusted))), Words.refusalCantReach.string, false),
    ]

    @Test(arguments: refusals)
    func anAddressThatCannotSignInStaysWithItsReason(check: AddressCheck, words: String, needsChange: Bool)
        async throws
    {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, check) })
        flow.address = "mira.marfa.so"

        await flow.continueWithAddress(using: browser.open)

        #expect(flow.step == .signIn)
        #expect(flow.refusal == SetupFlow.Refusal(words: words, needsChange: needsChange))
        #expect(browser.requests.isEmpty)
        #expect(!flow.isChecking)
    }

    @Test func aCanceledCheckSaysNothing() async throws {
        let flow = flow(answer: { _ in .checked(URL(filePath: "/"), .unreachable(.init(URLError(.cancelled)))) })
        flow.address = "mira.marfa.so"

        await flow.continueWithAddress(using: FakeBrowser().open)

        #expect(flow.step == .signIn)
        #expect(flow.refusal == nil)
    }

    @Test func textThatIsNotAnAddressIsRefusedInRed() async {
        let flow = flow(answer: { _ in .notAnAddress("Enter an address, such as marfa.example.com.") })
        flow.address = "not an address"

        await flow.continueWithAddress(using: FakeBrowser().open)

        #expect(
            flow.refusal
                == SetupFlow.Refusal(words: "Enter an address, such as marfa.example.com.", needsChange: true))
    }

    @Test func typingClearsARefusal() async {
        let flow = flow(answer: { _ in .notAnAddress("No.") })
        flow.address = "x"
        await flow.continueWithAddress(using: FakeBrowser().open)
        #expect(flow.refusal != nil)

        flow.address = "xy"

        #expect(flow.refusal == nil)
    }

    @Test func anEmptyFieldChecksNothing() async {
        let checked = CheckCount()
        let flow = flow(answer: { _ in
            await checked.add()
            return .notAnAddress("No.")
        })
        flow.address = "   "

        await flow.continueWithAddress(using: FakeBrowser().open)

        #expect(await checked.count == 0)
        #expect(flow.refusal == nil)
    }

    @Test func theFieldLocksWhileTheAddressIsRead() async throws {
        let gate = Gate()
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in
            await gate.wait()
            return .checked(address, .signIn)
        })
        flow.address = "mira.marfa.so"

        let run = Task { await flow.continueWithAddress(using: browser.open) }
        try await reach { flow.isChecking }
        await flow.continueWithAddress(using: browser.open)
        gate.open()
        await run.value

        #expect(!flow.isChecking)
        #expect(flow.step == .allow)
        try await reach { browser.isWaiting }
        #expect(browser.requests == [.signIn(address: address)])
    }

    @Test func setUpOneDuringACheckDropsTheCheck() async throws {
        let gate = Gate()
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in
            await gate.wait()
            return .checked(address, .signIn)
        })
        flow.address = "mira.marfa.so"

        let run = Task { await flow.continueWithAddress(using: browser.open) }
        try await reach { flow.isChecking }
        flow.setUpOne()
        #expect(flow.step == .setUp)
        #expect(!flow.isChecking)
        flow.signInInstead()
        gate.open()
        await run.value

        #expect(flow.step == .signIn)
        #expect(browser.requests.isEmpty)
        #expect(!flow.isWaiting)
    }

    @Test func backDuringAClaimsCheckDropsTheCheck() async throws {
        let gate = Gate()
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in
            await gate.wait()
            return .checked(address, .claim)
        })
        flow.setUpOne()
        flow.chooseAnotherComputer()
        flow.address = "mira.marfa.so"

        let run = Task { await flow.continueWithAddress(using: browser.open) }
        try await reach { flow.isChecking }
        flow.back()
        flow.chooseAnotherComputer()
        gate.open()
        await run.value

        #expect(flow.step == .claim)
        #expect(browser.requests.isEmpty)
        #expect(!flow.isChecking)
    }

    @Test func closingTheWindowDuringACheckDropsTheCheck() async throws {
        let gate = Gate()
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in
            await gate.wait()
            return .checked(address, .signIn)
        })
        flow.address = "mira.marfa.so"

        let run = Task { await flow.continueWithAddress(using: browser.open) }
        try await reach { flow.isChecking }
        flow.windowClosed()
        #expect(!flow.isChecking)
        flow.start()
        gate.open()
        await run.value

        #expect(flow.step == .signIn)
        #expect(browser.requests.isEmpty)
        #expect(!flow.isWaiting)
    }

    @Test func useADifferentMarfaDuringACheckDropsTheCheck() async throws {
        let gate = Gate()
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in
            await gate.wait()
            return .checked(address, .signIn)
        })
        flow.start(knownAddress: "mira.marfa.so")

        let run = Task { await flow.continueWithAddress(using: browser.open) }
        try await reach { flow.isChecking }
        await flow.useDifferentMarfa()
        gate.open()
        await run.value

        #expect(flow.step == .signIn)
        #expect(flow.address.isEmpty)
        #expect(browser.requests.isEmpty)
        #expect(!flow.isChecking)
    }

    @Test func aCheckThatReturnsAfterAFailedCloseKeepsWhyItFailed() async throws {
        let gate = Gate()
        let calls = Calls()
        calls.closeProblem = "“Lisbon” could not be saved."
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(
            answer: { _ in
                await gate.wait()
                return .checked(address, .signIn)
            }, calls: calls)
        flow.start(knownAddress: "mira.marfa.so")

        let run = Task { await flow.continueWithAddress(using: browser.open) }
        try await reach { flow.isChecking }
        await flow.useDifferentMarfa()
        gate.open()
        await run.value

        #expect(flow.refusal == SetupFlow.Refusal(words: "“Lisbon” could not be saved.", needsChange: false))
        #expect(browser.requests.isEmpty)
    }

    // MARK: Signing in

    @Test func aMarfaWithAnOwnerWaitsForTheBrowserThenFinishes() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .signIn) })
        flow.address = "mira.marfa.so"

        await flow.continueWithAddress(using: browser.open)

        #expect(flow.step == .allow)
        #expect(flow.visitedHost == "mira.marfa.so")
        try await reach { browser.isWaiting }
        #expect(browser.requests == [.signIn(address: address)])
        browser.answer(.opened)
        try await reach { flow.isFinished }
        #expect(!flow.isWaiting)
    }

    @Test func dontAllowReturnsToTheAddressInGrey() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .signIn) })
        flow.address = "mira.marfa.so"
        await flow.continueWithAddress(using: browser.open)
        try await reach { browser.isWaiting }

        browser.answer(.denied)

        try await reach { flow.step == .signIn }
        #expect(flow.refusal == SetupFlow.Refusal(words: Words.refusalNotAllowed("Marfa Browser"), needsChange: false))
        #expect(flow.address == "mira.marfa.so")
    }

    @Test func aFailedSignInSaysWhy() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .signIn) })
        flow.address = "mira.marfa.so"
        await flow.continueWithAddress(using: browser.open)
        try await reach { browser.isWaiting }

        browser.answer(.failed("The Marfa refused the sign-in."))

        try await reach { flow.step == .signIn }
        #expect(flow.refusal == SetupFlow.Refusal(words: "The Marfa refused the sign-in.", needsChange: false))
    }

    @Test func closingTheBrowserReturnsToTheAddress() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .signIn) })
        flow.address = "mira.marfa.so"
        await flow.continueWithAddress(using: browser.open)
        try await reach { browser.isWaiting }

        browser.answer(.canceled)

        try await reach { flow.step == .signIn }
        #expect(flow.refusal == nil)
        #expect(!flow.isWaiting)
    }

    @Test func cancelAndClosingTheWindowEndTheWait() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .signIn) })
        flow.address = "mira.marfa.so"
        await flow.continueWithAddress(using: browser.open)
        try await reach { browser.isWaiting }

        flow.windowClosed()

        #expect(flow.step == .signIn)
        #expect(!flow.isWaiting)
        try await reach { !browser.isWaiting }
        #expect(!flow.isFinished)
    }

    @Test func openPageAgainOpensTheSameSignIn() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .signIn) })
        flow.address = "mira.marfa.so"
        await flow.continueWithAddress(using: browser.open)
        try await reach { browser.isWaiting }

        await flow.openPageAgain(using: browser.open)
        try await reach { browser.requests.count == 2 }

        #expect(browser.requests == [.signIn(address: address), .signIn(address: address)])
        #expect(flow.step == .allow)
        browser.answer(.opened)
        try await reach { flow.isFinished }
    }

    @Test func aSecondOpenPageAgainWhileOneRunsDoesNothing() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .signIn) })
        flow.address = "mira.marfa.so"
        await flow.continueWithAddress(using: browser.open)
        try await reach { browser.isWaiting }

        let first = Task { await flow.openPageAgain(using: browser.open) }
        let second = Task { await flow.openPageAgain(using: browser.open) }
        await first.value
        await second.value
        try await reach { browser.requests.count >= 2 }

        #expect(browser.requests.count == 2)
        #expect(browser.waitingCount == 1)
        browser.answer(.opened)
        try await reach { flow.isFinished }
    }

    @Test func aBusySignInSaysSoAndIsNotAClose() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .signIn) })
        flow.address = "mira.marfa.so"
        await flow.continueWithAddress(using: browser.open)
        try await reach { browser.isWaiting }

        browser.answer(.busy)

        try await reach { !flow.isWaiting }
        #expect(flow.step == .signIn)
        #expect(flow.refusal == SetupFlow.Refusal(words: Words.refusalBusy.string, needsChange: false))
    }

    @Test func theWindowComesBackOnlyWhenTheBrowserReturns() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .signIn) })
        flow.address = "mira.marfa.so"
        await flow.continueWithAddress(using: browser.open)
        try await reach { browser.isWaiting }
        let before = flow.returnsFromBrowser

        flow.windowClosed()
        try await reach { !browser.isWaiting }
        await afterPendingTasks()
        #expect(flow.returnsFromBrowser == before)

        flow.start()
        flow.address = "mira.marfa.so"
        await flow.continueWithAddress(using: browser.open)
        try await reach { browser.isWaiting }
        flow.cancelVisit()
        try await reach { !browser.isWaiting }
        await afterPendingTasks()
        #expect(flow.returnsFromBrowser == before)

        await flow.continueWithAddress(using: browser.open)
        try await reach { browser.isWaiting }
        browser.answer(.denied)
        try await reach { flow.returnsFromBrowser == before + 1 }
    }

    @Test func anUnclaimedMarfaTypedToSignInGoesStraightToItsSetupPage() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .claim) })
        flow.address = "mira.marfa.so"

        await flow.continueWithAddress(using: browser.open)

        #expect(flow.step == .chooseOwner)
        #expect(flow.asksForSetupCode)
    }

    // MARK: Claiming elsewhere

    @Test func aClaimElsewhereOpensMarfasPageAndReturnsToTheClaimStep() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .claim) })
        flow.setUpOne()
        flow.chooseAnotherComputer()
        #expect(flow.step == .claim)
        flow.address = "mira.marfa.so"

        await flow.continueWithAddress(using: browser.open)

        #expect(flow.step == .chooseOwner)
        #expect(flow.asksForSetupCode)
        try await reach { browser.isWaiting }
        #expect(browser.requests == [.signIn(address: address)])
        browser.answer(.canceled)
        try await reach { flow.step == .claim }
    }

    @Test func aClaimOfAMarfaThatHasAnOwnerSaysSoOnTheAllowStep() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .signIn) })
        flow.setUpOne()
        flow.chooseAnotherComputer()
        flow.address = "mira.marfa.so"

        await flow.continueWithAddress(using: browser.open)

        #expect(flow.step == .allow)
        #expect(flow.foundOwner)
        #expect(Words.allowSayOwned("mira.marfa.so").contains("already has an owner"))
        try await reach { browser.isWaiting }
        browser.answer(.canceled)
        try await reach { flow.step == .claim }
    }

    @Test func openingThePageAgainKeepsSayingTheMarfaHasAnOwner() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .signIn) })
        flow.setUpOne()
        flow.chooseAnotherComputer()
        flow.address = "mira.marfa.so"
        await flow.continueWithAddress(using: browser.open)
        try await reach { browser.isWaiting }

        await flow.openPageAgain(using: browser.open)

        #expect(flow.step == .allow)
        #expect(flow.foundOwner)
        try await reach { browser.isWaiting }
        browser.answer(.canceled)
        try await reach { flow.step == .claim }
    }

    @Test func aSignInToAMarfaThatHasAnOwnerSaysNothingAboutAnOwner() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .signIn) })
        flow.address = "mira.marfa.so"

        await flow.continueWithAddress(using: browser.open)

        #expect(flow.step == .allow)
        #expect(!flow.foundOwner)
    }

    @Test func aClaimOfAMarfaWithoutAnOwnerSaysNothingAboutAnOwner() async throws {
        let address = try url("https://mira.marfa.so")
        let flow = flow(answer: { _ in .checked(address, .claim) })
        flow.setUpOne()
        flow.chooseAnotherComputer()
        flow.address = "mira.marfa.so"

        await flow.continueWithAddress(using: FakeBrowser().open)

        #expect(flow.step == .chooseOwner)
        #expect(!flow.foundOwner)
    }

    @Test func aClaimOfAMarfaThatDoesNotKnowItsAddressIsRefused() async throws {
        let flow = flow(answer: { _ in .checked(URL(filePath: "/"), .claimNeedsAddress) })
        flow.setUpOne()
        flow.chooseAnotherComputer()
        flow.address = "mira.marfa.so"

        await flow.continueWithAddress(using: FakeBrowser().open)

        #expect(flow.step == .claim)
        #expect(flow.refusal == SetupFlow.Refusal(words: Words.refusalNoAddressYet.string, needsChange: true))
    }

    @Test func aClaimedMarfaTypedToClaimSignsIn() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .signIn) })
        flow.setUpOne()
        flow.chooseAnotherComputer()
        flow.address = "mira.marfa.so"

        await flow.continueWithAddress(using: browser.open)

        #expect(flow.step == .allow)
        #expect(!flow.asksForSetupCode)
    }

    // MARK: Moving between steps

    @Test func backGoesToTheStepBefore() {
        let flow = flow()
        flow.setUpOne()
        #expect(flow.step == .setUp)
        flow.chooseThisMac()
        #expect(flow.step == .thisMac)
        flow.back()
        #expect(flow.step == .setUp)
        flow.chooseAnotherComputer()
        flow.back()
        #expect(flow.step == .setUp)
        flow.signInInstead()
        #expect(flow.step == .signIn)
    }

    @Test func aSignInThatEndedOffersItsAddressAgain() {
        let flow = flow()

        flow.start(knownAddress: "mira.marfa.so")

        #expect(flow.address == "mira.marfa.so")
        #expect(flow.knownAddress == "mira.marfa.so")
        #expect(flow.step == .signIn)
    }

    @Test func useADifferentMarfaClosesTheOneOpenFirst() async {
        let calls = Calls()
        let flow = flow(calls: calls)
        flow.start(knownAddress: "mira.marfa.so")

        await flow.useDifferentMarfa()

        #expect(calls.closes == 1)
        #expect(flow.address.isEmpty)
        #expect(flow.knownAddress == nil)
    }

    @Test func aMarfaThatCannotCloseStaysWithWhy() async {
        let calls = Calls()
        calls.closeProblem = "“Lisbon” could not be saved."
        let flow = flow(calls: calls)
        flow.start(knownAddress: "mira.marfa.so")

        await flow.useDifferentMarfa()

        #expect(flow.address == "mira.marfa.so")
        #expect(flow.refusal == SetupFlow.Refusal(words: "“Lisbon” could not be saved.", needsChange: false))
    }

    // MARK: Installing on this Mac

    @Test func installOnlyFromAnApplicationsFolder() {
        let calls = Calls()
        calls.inApplications = false
        let flow = flow(calls: calls)

        #expect(flow.installBlock == .notInApplications)
        calls.inApplications = true
        #expect(flow.installBlock == nil)
    }

    @Test func aBuildWithNoInstallerCannotInstall() async {
        let flow = flow(installer: nil)
        flow.setUpOne()
        flow.chooseThisMac()

        #expect(flow.installBlock == .notThisBuild)
        await flow.install(using: FakeBrowser().open)
        #expect(flow.step == .thisMac)
    }

    @Test func anInstallClaimsThroughItsSetupLinkThenIsReady() async throws {
        let installer = SteppedInstaller()
        let browser = FakeBrowser()
        let flow = flow(installer: installer)
        flow.setUpOne()
        flow.chooseThisMac()
        let made = try report()

        let run = Task { await flow.install(using: browser.open) }
        try await reach { flow.step == .installing }
        installer.send(.progress(.warning("Could not check who made the release.")))
        installer.send(.progress(.starting))
        try await reach { flow.programs.marfa == .installing(.starting) }
        installer.send(.finish(made))
        await run.value

        #expect(flow.programs.warnings == ["Could not check who made the release."])
        #expect(flow.step == .chooseOwner)
        #expect(!flow.asksForSetupCode)
        try await reach { browser.isWaiting }
        let link = try url("http://localhost:8613/setup#handoff=ticket")
        #expect(browser.requests == [.setupLink(address: made.address, link: link)])
        browser.answer(.opened)
        try await reach { flow.step == .ready(SetupFlow.ReadyMarfa(made)) }
        #expect(!flow.isFinished)
        flow.done()
        #expect(flow.isFinished)
    }

    @Test func anInstallOfAMarfaWithAnOwnerSignsIn() async throws {
        let installer = SteppedInstaller()
        let browser = FakeBrowser()
        let flow = flow(installer: installer)
        flow.setUpOne()
        flow.chooseThisMac()
        let made = try report(claimed: true)

        let run = Task { await flow.install(using: browser.open) }
        try await reach { flow.step == .installing }
        installer.send(.finish(made))
        await run.value

        #expect(flow.step == .allow)
        try await reach { browser.isWaiting }
        #expect(browser.requests == [.signIn(address: made.address)])
    }

    @Test func aFailedInstallShowsItsStageAndReasonAndCanTryAgain() async throws {
        let installer = SteppedInstaller()
        let flow = flow(installer: installer)
        flow.setUpOne()
        flow.chooseThisMac()
        let failure = InstallFailure(
            stage: .starting, kind: .refused, exitStatus: 1, reason: "port 8613 is in use\nmore", code: "install")

        let run = Task { await flow.install(using: FakeBrowser().open) }
        try await reach { flow.step == .installing }
        installer.send(.fail(failure))
        await run.value

        #expect(flow.step == .notInstalled(failure))
        #expect(LocalPrograms.Stage(failure.stage) == .starting)

        let again = Task { await flow.install(using: FakeBrowser().open) }
        try await reach { flow.step == .installing }
        installer.send(.finish(try report()))
        await again.value
        #expect(flow.step == .chooseOwner)
        #expect(installer.installCount == 2)
    }

    @Test func cancelStopsTheInstallAndReturnsToThisMac() async throws {
        let installer = SteppedInstaller()
        let flow = flow(installer: installer)
        flow.setUpOne()
        flow.chooseThisMac()

        let run = Task { await flow.install(using: FakeBrowser().open) }
        try await reach { flow.programs.isInstalling }
        flow.cancelInstall()
        installer.send(.progress(.starting))
        await run.value

        #expect(flow.step == .thisMac)
        #expect(!flow.programs.isInstalling)
    }

    @Test func anInstallGoesOnWhenTheWindowCloses() async throws {
        let installer = SteppedInstaller()
        let flow = flow(installer: installer)
        flow.setUpOne()
        flow.chooseThisMac()

        let run = Task { await flow.install(using: FakeBrowser().open) }
        try await reach { flow.programs.isInstalling }
        flow.windowClosed()
        flow.start()

        #expect(flow.step == .installing)
        installer.send(.finish(try report()))
        await run.value
        #expect(flow.step == .chooseOwner)
    }

    // MARK: The release's proof

    private static let asked = SetupFlow.Step.proofUnavailable(marfaProofUnavailable, release: "0.0.157")

    /// The setup window at S13c, after an install of Marfa 0.0.157 whose proof could not be downloaded.
    private func atTheQuestion(_ installer: SteppedInstaller) async throws -> SetupFlow {
        let flow = flow(installer: installer)
        flow.setUpOne()
        flow.chooseThisMac()
        installer.newest = "0.0.157"
        let run = Task { await flow.install(using: FakeBrowser().open) }
        try await reach { flow.step == .installing }
        installer.send(.fail(marfaProofUnavailable))
        await run.value
        return flow
    }

    @Test func aReleaseWhoseProofHoldsInstallsWithoutAsking() async throws {
        let installer = SteppedInstaller()
        let flow = flow(installer: installer)
        flow.setUpOne()
        flow.chooseThisMac()

        let run = Task { await flow.install(using: FakeBrowser().open) }
        try await reach { flow.step == .installing }
        installer.send(.finish(try report()))
        await run.value

        #expect(flow.step == .chooseOwner)
        #expect(installer.proofRequired == [true])
    }

    @Test func installAnywayInstallsTheReleaseItAskedAboutWithoutItsProofOnce() async throws {
        let installer = SteppedInstaller()
        let flow = try await atTheQuestion(installer)
        #expect(flow.step == Self.asked)
        installer.newest = "0.0.158"

        let anyway = Task { await flow.installAnyway(using: FakeBrowser().open) }
        try await reach { flow.step == .installing }
        let warning =
            "The proof of who made Marfa release 0.0.157 could not be fetched, so its install script runs checked only "
            + "against the release's own checksum file."
        installer.send(.progress(.warning(warning)))
        installer.send(.finish(try report()))
        await anyway.value

        #expect(flow.programs.warnings == [warning])
        #expect(flow.step == .chooseOwner)
        #expect(installer.releases == [nil, "0.0.157"])
        #expect(installer.proofRequired == [true, false])
    }

    @Test func tryAgainAtTheQuestionInstallsTheNewestReleaseOnlyWithItsProof() async throws {
        let installer = SteppedInstaller()
        let flow = try await atTheQuestion(installer)
        #expect(flow.canTryAgain)
        installer.newest = "0.0.158"

        let again = Task { await flow.install(using: FakeBrowser().open) }
        try await reach { flow.step == .installing }
        installer.send(.finish(try report()))
        await again.value

        #expect(flow.step == .chooseOwner)
        #expect(installer.releases == [nil, nil])
        #expect(installer.proofRequired == [true, true])
    }

    @Test func cancelAtTheQuestionInstallsNothingAndInstallAsksAgain() async throws {
        let installer = SteppedInstaller()
        let flow = try await atTheQuestion(installer)
        flow.back()
        #expect(flow.step == .thisMac)
        #expect(installer.installCount == 1)

        let again = Task { await flow.install(using: FakeBrowser().open) }
        try await reach { flow.step == .installing }
        installer.send(.fail(marfaProofUnavailable))
        await again.value
        #expect(flow.step == Self.asked)
        #expect(installer.proofRequired == [true, true])
    }

    @Test func aProofThatCannotBeDownloadedBeforeTheReleaseIsKnownOffersOnlyTryAgain() async throws {
        let installer = SteppedInstaller()
        let flow = flow(installer: installer)
        flow.setUpOne()
        flow.chooseThisMac()

        let run = Task { await flow.install(using: FakeBrowser().open) }
        try await reach { flow.step == .installing }
        installer.send(.fail(marfaProofUnavailable))
        await run.value

        #expect(flow.step == .notInstalled(marfaProofUnavailable))
        #expect(flow.canTryAgain)
    }

    @Test func aReleaseWhoseProofFailsIsRefusedWithNoWayPast() async throws {
        let installer = SteppedInstaller()
        let flow = flow(installer: installer)
        flow.setUpOne()
        flow.chooseThisMac()
        let failed = InstallFailure(
            stage: .downloading, kind: .proofFailed,
            reason: "The proof of Marfa release 0.0.157 does not hold. Nothing was installed.")

        let run = Task { await flow.install(using: FakeBrowser().open) }
        try await reach { flow.step == .installing }
        installer.send(.fail(failed))
        await run.value
        #expect(flow.step == .notInstalled(failed))
        #expect(!flow.canTryAgain)

        // Ends an install that should not start, so a regression fails here instead of waiting.
        installer.send(.fail(failed))
        installer.send(.fail(failed))
        await flow.installAnyway(using: FakeBrowser().open)
        await flow.install(using: FakeBrowser().open)
        #expect(flow.step == .notInstalled(failed))
        #expect(installer.proofRequired == [true])
    }

    @Test func anInstallWithoutTheProofThatLosesItsConnectionFailsLikeAnyInstall() async throws {
        let installer = SteppedInstaller()
        let flow = try await atTheQuestion(installer)
        let offline = InstallFailure(
            stage: .downloading, kind: .network, reason: "The install script could not be downloaded.")

        let anyway = Task { await flow.installAnyway(using: FakeBrowser().open) }
        try await reach { flow.step == .installing }
        installer.send(.fail(offline))
        await anyway.value
        #expect(flow.step == .notInstalled(offline))
        #expect(flow.canTryAgain)

        let again = Task { await flow.install(using: FakeBrowser().open) }
        try await reach { flow.step == .installing }
        installer.send(.fail(marfaProofUnavailable))
        await again.value
        #expect(flow.step == Self.asked)
        #expect(installer.proofRequired == [true, false, true])
    }

    @Test func closingTheWindowOrQuittingAtTheQuestionLeavesNothingUnderWay() async throws {
        let installer = SteppedInstaller()
        let flow = try await atTheQuestion(installer)
        #expect(!flow.asksBeforeClosing)
        #expect(!flow.programs.isInstalling)
        #expect(!flow.programs.hasWorkToFinish)

        flow.windowClosed()
        flow.start()
        #expect(flow.step == .signIn)
        #expect(installer.installCount == 1)
    }

    // MARK: The setup link

    @Test func openPageAgainMakesAFreshSetupLink() async throws {
        let installer = SteppedInstaller()
        let browser = FakeBrowser()
        let flow = flow(installer: installer)
        flow.setUpOne()
        flow.chooseThisMac()
        let made = try report()
        installer.giveLinks([try setupLink("second")])
        let run = Task { await flow.install(using: browser.open) }
        try await reach { flow.step == .installing }
        installer.send(.finish(made))
        await run.value
        try await reach { browser.isWaiting }

        await flow.openPageAgain(using: browser.open)
        try await reach { browser.requests.count == 2 }

        let fresh = try url("http://localhost:8613/setup#handoff=second")
        #expect(browser.requests.last == .setupLink(address: made.address, link: fresh))
        #expect(installer.linkCount == 1)
        #expect(flow.step == .chooseOwner)
        browser.answer(.opened)
        try await reach { flow.step == .ready(SetupFlow.ReadyMarfa(made)) }
    }

    @Test func openPageAgainSignsInOnceTheMarfaHasAnOwner() async throws {
        let installer = SteppedInstaller()
        let browser = FakeBrowser()
        let flow = flow(installer: installer)
        flow.setUpOne()
        flow.chooseThisMac()
        let made = try report()
        let run = Task { await flow.install(using: browser.open) }
        try await reach { flow.step == .installing }
        installer.send(.finish(made))
        await run.value
        try await reach { browser.isWaiting }

        await flow.openPageAgain(using: browser.open)
        try await reach { browser.requests.count == 2 }

        #expect(browser.requests.last == .signIn(address: made.address))
        #expect(flow.step == .allow)
    }

    @Test func aSecondOpenPageAgainOnTheSetupLinkKeepsTheFirstSignIn() async throws {
        let installer = SteppedInstaller()
        let browser = FakeBrowser()
        let flow = flow(installer: installer)
        flow.setUpOne()
        flow.chooseThisMac()
        let made = try report()
        installer.giveLinks([try setupLink("second"), try setupLink("third")])
        let run = Task { await flow.install(using: browser.open) }
        try await reach { flow.step == .installing }
        installer.send(.finish(made))
        await run.value
        try await reach { browser.isWaiting }

        let first = Task { await flow.openPageAgain(using: browser.open) }
        let second = Task { await flow.openPageAgain(using: browser.open) }
        await first.value
        await second.value
        try await reach { browser.requests.count >= 2 }

        #expect(installer.linkCount == 1)
        #expect(browser.requests.count == 2)
        #expect(browser.waitingCount == 1)
        browser.answer(.opened)
        try await reach { flow.step == .ready(SetupFlow.ReadyMarfa(made)) }
    }

    @Test func aSetupLinkThatCannotBeMadeSaysWhy() async throws {
        let installer = SteppedInstaller()
        let browser = FakeBrowser()
        let flow = flow(installer: installer)
        flow.setUpOne()
        flow.chooseThisMac()
        let made = try report()
        installer.failLinks(
            InstallFailure(stage: .setupLink, kind: .refused, exitStatus: 1, reason: "the server is not running"))
        let run = Task { await flow.install(using: browser.open) }
        try await reach { flow.step == .installing }
        installer.send(.finish(made))
        await run.value
        try await reach { browser.isWaiting }

        await flow.openPageAgain(using: browser.open)

        #expect(flow.step == .signIn)
        #expect(flow.address == made.address.absoluteString)
        #expect(flow.refusal == SetupFlow.Refusal(words: "the server is not running", needsChange: false))
        #expect(!flow.isWaiting)
    }

    @Test func closingTheBrowserOnASetupLinkKeepsTheWait() async throws {
        let installer = SteppedInstaller()
        let browser = FakeBrowser()
        let flow = flow(installer: installer)
        flow.setUpOne()
        flow.chooseThisMac()
        let run = Task { await flow.install(using: browser.open) }
        try await reach { flow.step == .installing }
        installer.send(.finish(try report()))
        await run.value
        try await reach { browser.isWaiting }

        browser.answer(.canceled)
        try await reach { !flow.isWaiting }

        #expect(flow.step == .chooseOwner)
    }

    // MARK: Words

    @Test func anAddressIsShownByItsHostAndPort() throws {
        #expect(SetupFlow.shown(try url("https://mira.marfa.so")) == "mira.marfa.so")
        #expect(SetupFlow.shown(try url("http://localhost:8613")) == "localhost:8613")
    }

    @Test func readySaysWhereBackupsAreSetUp() throws {
        let made = SetupFlow.ReadyMarfa(try report())
        #expect(made.folder.path(percentEncoded: false) == "/Users/me/marfa-server/")
        #expect(SetupFlow.readySay(of: made).hasSuffix(Words.readyBackups.string))
        let backedUp = SetupFlow.ReadyMarfa(try report(backups: "ok"))
        #expect(SetupFlow.readySay(of: backedUp) == Words.readySay("localhost:8613"))
    }
}

/// Counts the checks a test let through.
actor CheckCount {
    private(set) var count = 0
    func add() { count += 1 }
}

@Suite struct ScreenFitTests {
    private let visible = CGRect(x: 0, y: 0, width: 1920, height: 1055)

    @Test func aWindowThatGrewPastTheFootOfTheScreenMovesUp() {
        let grown = CGRect(x: 760, y: -110, width: 400, height: 809)
        #expect(SetupFlow.fitted(grown, in: visible) == CGRect(x: 760, y: 0, width: 400, height: 809))
    }

    @Test func aWindowAboveTheTopMovesDown() {
        let high = CGRect(x: 760, y: 400, width: 400, height: 809)
        #expect(SetupFlow.fitted(high, in: visible) == CGRect(x: 760, y: 246, width: 400, height: 809))
    }

    @Test func aWindowOnTheScreenStays() {
        let shown = CGRect(x: 760, y: 275, width: 400, height: 505)
        #expect(SetupFlow.fitted(shown, in: visible) == shown)
    }
}
