import CoreGraphics
import Foundation
import Marfa
import MarfaInstall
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
        await settle { flow.isChecking }
        await flow.continueWithAddress(using: browser.open)
        await gate.open()
        await run.value

        #expect(!flow.isChecking)
        #expect(flow.step == .allow)
        await settle { browser.isWaiting }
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
        await settle { flow.isChecking }
        flow.setUpOne()
        #expect(flow.step == .setUp)
        #expect(!flow.isChecking)
        flow.signInInstead()
        await gate.open()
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
        await settle { flow.isChecking }
        flow.back()
        flow.chooseAnotherComputer()
        await gate.open()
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
        await settle { flow.isChecking }
        flow.windowClosed()
        #expect(!flow.isChecking)
        flow.start()
        await gate.open()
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
        await settle { flow.isChecking }
        await flow.useDifferentMarfa()
        await gate.open()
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
        await settle { flow.isChecking }
        await flow.useDifferentMarfa()
        await gate.open()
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
        await settle { browser.isWaiting }
        #expect(browser.requests == [.signIn(address: address)])
        browser.answer(.opened)
        await settle { flow.isFinished }
        #expect(!flow.isWaiting)
    }

    @Test func dontAllowReturnsToTheAddressInGrey() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .signIn) })
        flow.address = "mira.marfa.so"
        await flow.continueWithAddress(using: browser.open)
        await settle { browser.isWaiting }

        browser.answer(.denied)

        await settle { flow.step == .signIn }
        #expect(flow.refusal == SetupFlow.Refusal(words: Words.refusalNotAllowed("Marfa Browser"), needsChange: false))
        #expect(flow.address == "mira.marfa.so")
    }

    @Test func aFailedSignInSaysWhy() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .signIn) })
        flow.address = "mira.marfa.so"
        await flow.continueWithAddress(using: browser.open)
        await settle { browser.isWaiting }

        browser.answer(.failed("The Marfa refused the sign-in."))

        await settle { flow.step == .signIn }
        #expect(flow.refusal == SetupFlow.Refusal(words: "The Marfa refused the sign-in.", needsChange: false))
    }

    @Test func closingTheBrowserReturnsToTheAddress() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .signIn) })
        flow.address = "mira.marfa.so"
        await flow.continueWithAddress(using: browser.open)
        await settle { browser.isWaiting }

        browser.answer(.canceled)

        await settle { flow.step == .signIn }
        #expect(flow.refusal == nil)
        #expect(!flow.isWaiting)
    }

    @Test func cancelAndClosingTheWindowEndTheWait() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .signIn) })
        flow.address = "mira.marfa.so"
        await flow.continueWithAddress(using: browser.open)
        await settle { browser.isWaiting }

        flow.windowClosed()

        #expect(flow.step == .signIn)
        #expect(!flow.isWaiting)
        await settle { !browser.isWaiting }
        #expect(!flow.isFinished)
    }

    @Test func openPageAgainOpensTheSameSignIn() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .signIn) })
        flow.address = "mira.marfa.so"
        await flow.continueWithAddress(using: browser.open)
        await settle { browser.isWaiting }

        await flow.openPageAgain(using: browser.open)
        await settle { browser.requests.count == 2 }

        #expect(browser.requests == [.signIn(address: address), .signIn(address: address)])
        #expect(flow.step == .allow)
        browser.answer(.opened)
        await settle { flow.isFinished }
    }

    @Test func aSecondOpenPageAgainWhileOneRunsDoesNothing() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .signIn) })
        flow.address = "mira.marfa.so"
        await flow.continueWithAddress(using: browser.open)
        await settle { browser.isWaiting }

        let first = Task { await flow.openPageAgain(using: browser.open) }
        let second = Task { await flow.openPageAgain(using: browser.open) }
        await first.value
        await second.value
        await settle { browser.requests.count >= 2 }
        for _ in 0..<20 { await Task.yield() }

        #expect(browser.requests.count == 2)
        #expect(browser.waitingCount == 1)
        browser.answer(.opened)
        await settle { flow.isFinished }
    }

    @Test func aBusySignInSaysSoAndIsNotAClose() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .signIn) })
        flow.address = "mira.marfa.so"
        await flow.continueWithAddress(using: browser.open)
        await settle { browser.isWaiting }

        browser.answer(.busy)

        await settle { !flow.isWaiting }
        #expect(flow.step == .signIn)
        #expect(flow.refusal == SetupFlow.Refusal(words: Words.refusalBusy.string, needsChange: false))
    }

    @Test func theWindowComesBackOnlyWhenTheBrowserReturns() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .signIn) })
        flow.address = "mira.marfa.so"
        await flow.continueWithAddress(using: browser.open)
        await settle { browser.isWaiting }
        let before = flow.returnsFromBrowser

        flow.windowClosed()
        await settle { !browser.isWaiting }
        for _ in 0..<20 { await Task.yield() }
        #expect(flow.returnsFromBrowser == before)

        flow.start()
        flow.address = "mira.marfa.so"
        await flow.continueWithAddress(using: browser.open)
        await settle { browser.isWaiting }
        flow.cancelVisit()
        await settle { !browser.isWaiting }
        for _ in 0..<20 { await Task.yield() }
        #expect(flow.returnsFromBrowser == before)

        await flow.continueWithAddress(using: browser.open)
        await settle { browser.isWaiting }
        browser.answer(.denied)
        await settle { flow.returnsFromBrowser == before + 1 }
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
        await settle { browser.isWaiting }
        #expect(browser.requests == [.signIn(address: address)])
        browser.answer(.canceled)
        await settle { flow.step == .claim }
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
        await settle { browser.isWaiting }
        browser.answer(.canceled)
        await settle { flow.step == .claim }
    }

    @Test func openingThePageAgainKeepsSayingTheMarfaHasAnOwner() async throws {
        let address = try url("https://mira.marfa.so")
        let browser = FakeBrowser()
        let flow = flow(answer: { _ in .checked(address, .signIn) })
        flow.setUpOne()
        flow.chooseAnotherComputer()
        flow.address = "mira.marfa.so"
        await flow.continueWithAddress(using: browser.open)
        await settle { browser.isWaiting }

        await flow.openPageAgain(using: browser.open)

        #expect(flow.step == .allow)
        #expect(flow.foundOwner)
        await settle { browser.isWaiting }
        browser.answer(.canceled)
        await settle { flow.step == .claim }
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
        await settle { flow.step == .installing }
        installer.send(.progress(.warning("Could not check who made the release.")))
        installer.send(.progress(.starting))
        await settle { flow.programs.marfa == .installing(.starting) }
        installer.send(.finish(made))
        await run.value

        #expect(flow.programs.warnings == ["Could not check who made the release."])
        #expect(flow.step == .chooseOwner)
        #expect(!flow.asksForSetupCode)
        await settle { browser.isWaiting }
        let link = try url("http://localhost:8613/setup#handoff=ticket")
        #expect(browser.requests == [.setupLink(address: made.address, link: link)])
        browser.answer(.opened)
        await settle { flow.step == .ready(made) }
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
        await settle { flow.step == .installing }
        installer.send(.finish(made))
        await run.value

        #expect(flow.step == .allow)
        await settle { browser.isWaiting }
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
        await settle { flow.step == .installing }
        installer.send(.fail(failure))
        await run.value

        #expect(flow.step == .notInstalled(failure))
        #expect(LocalPrograms.Stage(failure.stage) == .starting)

        let again = Task { await flow.install(using: FakeBrowser().open) }
        await settle { flow.step == .installing }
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
        await settle { flow.programs.isInstalling }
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
        await settle { flow.programs.isInstalling }
        flow.windowClosed()
        flow.start()

        #expect(flow.step == .installing)
        installer.send(.finish(try report()))
        await run.value
        #expect(flow.step == .chooseOwner)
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
        await settle { flow.step == .installing }
        installer.send(.finish(made))
        await run.value
        await settle { browser.isWaiting }

        await flow.openPageAgain(using: browser.open)
        await settle { browser.requests.count == 2 }

        let fresh = try url("http://localhost:8613/setup#handoff=second")
        #expect(browser.requests.last == .setupLink(address: made.address, link: fresh))
        #expect(installer.linkCount == 1)
        #expect(flow.step == .chooseOwner)
        browser.answer(.opened)
        await settle { flow.step == .ready(made) }
    }

    @Test func openPageAgainSignsInOnceTheMarfaHasAnOwner() async throws {
        let installer = SteppedInstaller()
        let browser = FakeBrowser()
        let flow = flow(installer: installer)
        flow.setUpOne()
        flow.chooseThisMac()
        let made = try report()
        let run = Task { await flow.install(using: browser.open) }
        await settle { flow.step == .installing }
        installer.send(.finish(made))
        await run.value
        await settle { browser.isWaiting }

        await flow.openPageAgain(using: browser.open)
        await settle { browser.requests.count == 2 }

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
        await settle { flow.step == .installing }
        installer.send(.finish(made))
        await run.value
        await settle { browser.isWaiting }

        let first = Task { await flow.openPageAgain(using: browser.open) }
        let second = Task { await flow.openPageAgain(using: browser.open) }
        await first.value
        await second.value
        await settle { browser.requests.count >= 2 }
        for _ in 0..<20 { await Task.yield() }

        #expect(installer.linkCount == 1)
        #expect(browser.requests.count == 2)
        #expect(browser.waitingCount == 1)
        browser.answer(.opened)
        await settle { flow.step == .ready(made) }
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
        await settle { flow.step == .installing }
        installer.send(.finish(made))
        await run.value
        await settle { browser.isWaiting }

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
        await settle { flow.step == .installing }
        installer.send(.finish(try report()))
        await run.value
        await settle { browser.isWaiting }

        browser.answer(.canceled)
        await settle { !flow.isWaiting }

        #expect(flow.step == .chooseOwner)
    }

    // MARK: Words

    @Test func anAddressIsShownByItsHostAndPort() throws {
        #expect(SetupFlow.shown(try url("https://mira.marfa.so")) == "mira.marfa.so")
        #expect(SetupFlow.shown(try url("http://localhost:8613")) == "localhost:8613")
        #expect(SetupFlow.shownAddress(of: try report()) == "localhost:8613")
    }

    @Test func readyOffersTheSettingsFileAndSaysWhereBackupsAreSetUp() throws {
        let made = try report()
        #expect(SetupFlow.settingsFile(of: made).path(percentEncoded: false) == "/Users/me/marfa-server/marfa.env")
        #expect(SetupFlow.readySay(of: made).hasSuffix(Words.readyBackups.string))
        #expect(SetupFlow.readySay(of: try report(backups: "ok")) == Words.readySay("localhost:8613"))
    }
}

/// Counts the checks a test let through.
actor CheckCount {
    private(set) var count = 0
    func add() { count += 1 }
}

/// Holds a check until the test opens it.
actor Gate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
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
