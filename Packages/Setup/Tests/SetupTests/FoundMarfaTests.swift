import Foundation
import Marfa
import MarfaInstall
import Synchronization
import TestSupport
import Testing

@testable import Setup

/// What setup and This Mac do with a Marfa that Terminal, Homebrew or an install that stopped left on this Mac.
@MainActor @Suite(.timeLimit(.minutes(1))) struct FoundMarfaTests {
    private let address = URL(string: "http://localhost:8613") ?? URL(filePath: "/")

    /// The setup window at On This Mac, once it has read this Mac.
    private func atThisMac(_ marfa: FakeLocalMarfa, answering check: AddressCheck = .signIn) async throws -> SetupFlow {
        let address = address
        let flow = flow(answer: { _ in .checked(address, check) }, installer: marfa)
        flow.setUpOne()
        flow.chooseThisMac()
        try await reach { flow.offer != .looking }
        return flow
    }

    // MARK: Setup

    @Test func aCleanMacIsOfferedAnInstall() async throws {
        let marfa = FakeLocalMarfa()
        let flow = try await atThisMac(marfa)
        #expect(flow.offer == .install(continuing: nil, served: false))

        await flow.install(using: FakeBrowser().open)

        #expect(marfa.calls == ["install"])
        #expect(marfa.state.withLock { $0.installed } == [marfa.configuration])
        #expect(flow.step == .chooseOwner)
    }

    @Test func aMarfaInAnotherFolderIsSignedInToAndNothingIsInstalled() async throws {
        let found = foundMarfa(folder: "/Users/mira/Work/marfa", name: "work")
        let marfa = FakeLocalMarfa(status: .installed(found, try serverStatus()))
        let flow = try await atThisMac(marfa)
        #expect(flow.offer == .use(found, try serverStatus()))
        let browser = FakeBrowser()

        await flow.useMarfa(using: browser.open)

        #expect(flow.step == .allow)
        try await reach { browser.isWaiting }
        #expect(browser.requests == [.signIn(address: address)])
        #expect(marfa.calls.isEmpty)
        browser.answer(.opened)
        try await reach { flow.isFinished }
    }

    @Test func cancelAtTheSignInGoesBackToTheMarfaThereReadyToUse() async throws {
        let flow = try await atThisMac(FakeLocalMarfa(status: .installed(try serverStatus())))
        await flow.useMarfa(using: FakeBrowser().open)
        #expect(flow.step == .allow)

        flow.cancelVisit()

        #expect(flow.step == .thisMac)
        #expect(!flow.isChecking)
        await flow.useMarfa(using: FakeBrowser().open)
        #expect(flow.step == .allow)
    }

    /// As an app that quit during its first install leaves it.
    @Test func aMarfaWithNoOwnerGetsItsSetupLinkThenIsReady() async throws {
        let marfa = FakeLocalMarfa(status: .installed(try serverStatus(claimed: false)))
        let link = try setupLink("first")
        marfa.set { $0.link = link }
        let flow = try await atThisMac(marfa, answering: .claim)
        let browser = FakeBrowser()

        await flow.useMarfa(using: browser.open)

        #expect(flow.step == .chooseOwner)
        #expect(!flow.asksForSetupCode)
        try await reach { browser.isWaiting }
        #expect(browser.requests == [.setupLink(address: address, link: link.url)])
        browser.answer(.opened)
        try await reach {
            if case .ready(let ready) = flow.step { ready.keepsSettingsFile } else { false }
        }
        #expect(marfa.calls.isEmpty)
    }

    @Test func aStoppedMarfaIsStartedFirst() async throws {
        let marfa = FakeLocalMarfa(status: .installed(try serverStatus(running: false)))
        let flow = try await atThisMac(marfa)

        await flow.useMarfa(using: FakeBrowser().open)

        #expect(marfa.calls == ["start"])
        #expect(flow.step == .allow)
    }

    @Test func aStoppedMarfaThatDoesNotStartSaysWhyAndOpensNothing() async throws {
        let marfa = FakeLocalMarfa(status: .installed(try serverStatus(running: false)))
        marfa.set { $0.startFailure = InstallFailure(stage: .start, kind: .refused, reason: "the port is taken") }
        let flow = try await atThisMac(marfa)
        let browser = FakeBrowser()

        await flow.useMarfa(using: browser.open)

        #expect(flow.step == .thisMac)
        #expect(flow.refusal?.words == "It didn’t start. the port is taken")
        #expect(!flow.isChecking)
        #expect(browser.requests.isEmpty)
    }

    @Test func anOlderMarfaIsUpdatedOnlyOnceThePersonAgreesThenSignedInTo() async throws {
        let marfa = FakeLocalMarfa(status: .installed(try serverStatus(release: "0.0.150")))
        let newer = try serverStatus(release: "0.0.199")
        marfa.set { $0.upgrades = .installed(newer) }
        let flow = try await atThisMac(marfa)
        #expect(flow.offer == .update(foundMarfa(release: "0.0.150")))
        await flow.useMarfa(using: FakeBrowser().open)
        #expect(marfa.calls.isEmpty)

        await flow.update(using: FakeBrowser().open)

        #expect(marfa.calls == ["install programs", "upgrade"])
        #expect(flow.step == .allow)
    }

    /// A Marfa that is stopped may not say its release, and answers as too old once it is started.
    @Test func aMarfaThatAnswersAsTooOldIsOfferedItsUpdate() async throws {
        let marfa = FakeLocalMarfa(status: .installed(try serverStatus(release: nil)))
        let flow = try await atThisMac(marfa, answering: .tooOld(served: "0.0.150", oldest: "0.0.160"))

        await flow.useMarfa(using: FakeBrowser().open)

        #expect(flow.offer == .update(foundMarfa(release: nil)))
        #expect(marfa.calls.isEmpty)
    }

    @Test func homebrewsOlderMarfaShowsHomebrewsCommandAndReplacesNothing() async throws {
        let found = foundMarfa(release: "0.0.150", isFromHomebrew: true)
        let marfa = FakeLocalMarfa(status: .installed(found, try serverStatus(release: "0.0.150")))
        let flow = try await atThisMac(marfa)

        let answer = HomebrewAnswer(
            reason: "Homebrew installed it. Run: brew upgrade marfa", command: "brew upgrade marfa")
        try await reach { flow.offer == .updateWithHomebrew(found, answer) }
        await flow.update(using: FakeBrowser().open)
        #expect(marfa.calls.isEmpty)
    }

    @Test func aMarfaWhoseFolderIsMissingIsFoundAgainOnceItsDiskIsConnected() async throws {
        let found = foundMarfa(folder: "/Volumes/Work/marfa-server")
        let marfa = FakeLocalMarfa()
        marfa.set { $0.statusFailure = InstallFailure(stage: .status, kind: .installMissing(found), reason: "") }
        let flow = try await atThisMac(marfa)
        #expect(flow.offer == .findFolder(found))

        let status = try serverStatus()
        marfa.set {
            $0.statusFailure = nil
            $0.status = .installed(found, status)
        }
        await flow.lookAtThisMac()

        #expect(flow.offer == .use(found, status))
    }

    /// The missing Marfa has the name a new one takes by default, as `marfa server install --dir` gives it.
    @Test func aNewMarfaGoesBesideAMissingOneUnderAnotherName() async throws {
        let found = foundMarfa(folder: "/Volumes/Work/marfa-server")
        let marfa = FakeLocalMarfa()
        marfa.set {
            $0.statusFailure = InstallFailure(stage: .status, kind: .installMissing(found), reason: "")
            $0.namesInUse = ["marfa"]
        }
        let flow = try await atThisMac(marfa)

        await flow.install(using: FakeBrowser().open)

        let (installed, passedOver) = marfa.state.withLock { ($0.installed, $0.passedOver) }
        #expect(installed.map(\.name) == ["marfa-2"])
        #expect(installed.map(\.serverFolder.lastPathComponent) == ["marfa-server-2"])
        #expect(passedOver == [found])
        #expect(flow.step == .chooseOwner)
    }

    @Test func aReleaseThisAppIsTooOldToCheckOffersNoTryAgain() async throws {
        let marfa = FakeLocalMarfa()
        let outdated = InstallFailure(stage: .downloading, kind: .proofOutdated, reason: "It names a new key.")
        marfa.set { $0.installFailure = outdated }
        let flow = try await atThisMac(marfa)

        await flow.install(using: FakeBrowser().open)

        #expect(flow.step == .notInstalled(outdated))
        #expect(!flow.canTryAgain)
    }

    // MARK: A Marfa that can't start as it is

    private let didNotStart = InstallFailure(stage: .starting, kind: .refused, reason: "the port is taken")

    /// As `marfa server start` refuses an install whose programs are another release than it is on.
    private let refusesItsPrograms = InstallFailure(
        stage: .start, kind: .refused, exitStatus: 2,
        reason: "this install is on 0.0.190, and the programs its service runs are now 0.0.199: `marfa server upgrade "
            + "--dir '/Users/mira/marfa-server'` moves it to 0.0.199, once 0.0.199 has said it opens the database",
        code: "usage")

    /// A first install whose server never served, so the Marfa it left reports no release.
    private func afterAnInstallThatNeverServed(_ marfa: FakeLocalMarfa, running: Bool = false) async throws
        -> SetupFlow
    {
        let left = try serverStatus(running: running, answering: false, release: nil)
        let (didNotStart, refused) = (didNotStart, refusesItsPrograms)
        marfa.set {
            $0.installs = .installed(left)
            $0.installFailure = didNotStart
            $0.startFailure = refused
        }
        let flow = try await atThisMac(marfa)
        await flow.install(using: FakeBrowser().open)
        #expect(flow.step == .notInstalled(didNotStart))
        return flow
    }

    /// It reads as running when launchd has just started it once more.
    @Test(arguments: [false, true])
    func tryAgainStartsAFirstInstallThatNeverServed(running: Bool) async throws {
        let marfa = FakeLocalMarfa()
        let flow = try await afterAnInstallThatNeverServed(marfa, running: running)
        let served = try serverStatus()
        marfa.set { $0.upgrades = .installed(served) }

        await flow.tryAgain(using: FakeBrowser().open)

        #expect(marfa.calls == ["install", "upgrade"])
        #expect(flow.step == .allow)
    }

    @Test func tryAgainKeepsTheLogWhenAFirstInstallStillDoesNotStart() async throws {
        let marfa = FakeLocalMarfa()
        let flow = try await afterAnInstallThatNeverServed(marfa)
        let still = InstallFailure(stage: .upgrade, kind: .refused, reason: "the port is still taken")
        marfa.set { $0.upgradeFailure = still }

        for _ in 0..<2 {
            await flow.tryAgain(using: FakeBrowser().open)
            #expect(flow.step == .notInstalled(still))
            #expect(flow.canTryAgain)
            #expect(!flow.isChecking)
        }
        #expect(marfa.calls == ["install", "upgrade", "upgrade"])
    }

    @Test func thisMacStartsAMarfaThatNeverServed() async throws {
        let marfa = FakeLocalMarfa(status: .installed(try serverStatus(running: false, release: nil)))
        let served = try serverStatus()
        marfa.set { $0.upgrades = .installed(served) }
        let programs = thisMac(marfa: marfa)
        await programs.readThisMac(open: nil)

        await programs.startMarfa()

        #expect(marfa.calls == ["upgrade"])
        #expect(programs.thisMacMarfa == .installed(served))
        #expect(programs.marfaProblem == nil)
    }

    @Test func aStoppedMarfaOnAnotherReleaseThanItsProgramsIsOfferedItsUpdate() async throws {
        let marfa = FakeLocalMarfa(status: .installed(try serverStatus(running: false)))
        let (refused, newer) = (refusesItsPrograms, try serverStatus(release: "0.0.199"))
        marfa.set {
            $0.startFailure = refused
            $0.upgrades = .installed(newer)
        }
        let flow = try await atThisMac(marfa)

        await flow.useMarfa(using: FakeBrowser().open)

        #expect(flow.offer == .update(foundMarfa()))
        #expect(flow.refusal == nil)
        #expect(marfa.calls == ["start"])

        await flow.update(using: FakeBrowser().open)

        #expect(marfa.calls == ["start", "install programs", "upgrade"])
        #expect(flow.step == .allow)
        #expect(flow.programs.marfaProblem == nil)
    }

    /// As `brew upgrade` leaves it.
    ///
    /// One that never served is refused in the same way.
    @Test(arguments: ["0.0.190", nil])
    func homebrewsStoppedMarfaOnAnotherReleaseShowsHomebrewsCommand(release: String?) async throws {
        let found = foundMarfa(release: release, isFromHomebrew: true)
        let marfa = FakeLocalMarfa(status: .installed(found, try serverStatus(running: false, release: release)))
        let refused = refusesItsPrograms
        marfa.set { $0.startFailure = refused }
        let flow = try await atThisMac(marfa)

        await flow.useMarfa(using: FakeBrowser().open)

        let answer = HomebrewAnswer(
            reason: "Homebrew installed it. Run: brew upgrade marfa", command: "brew upgrade marfa")
        #expect(flow.offer == .updateWithHomebrew(found, answer))
        #expect(marfa.calls == ["start"])
    }

    @Test func thisMacUpdatesAStoppedMarfaOnAnotherReleaseThanItsPrograms() async throws {
        let marfa = FakeLocalMarfa(status: .installed(try serverStatus(running: false)))
        let (refused, newer) = (refusesItsPrograms, try serverStatus(release: "0.0.199"))
        marfa.set {
            $0.startFailure = refused
            $0.upgrades = .installed(newer)
        }
        let programs = thisMac(marfa: marfa)
        await programs.readThisMac(open: nil)
        await programs.startMarfa()

        let row = rows(programs, context()).marfa
        #expect(row?.line == RowLine(words: "It can’t start until it’s updated.", needsYou: true))
        #expect(row?.end == .buttons([RowButton(action: .start), RowButton(action: .update, isMain: true)]))

        await programs.updateToItsPrograms()

        #expect(marfa.calls == ["start", "upgrade"])
        #expect(programs.thisMacMarfa == .installed(newer))
        #expect(programs.marfaProblem == nil)
    }

    // MARK: Trying a failed update again

    /// A Marfa older than this app opens, whose update stopped.
    private func afterAFailedUpdate(_ marfa: FakeLocalMarfa) async throws -> SetupFlow {
        let failure = InstallFailure(stage: .upgrade, kind: .refused, reason: "the disk is full")
        let older = try serverStatus(release: "0.0.150")
        marfa.set {
            $0.status = .installed(older)
            $0.upgradeFailure = failure
        }
        let flow = try await atThisMac(marfa)
        await flow.update(using: FakeBrowser().open)
        #expect(flow.step == .notInstalled(failure))
        return flow
    }

    private var work: FoundMarfa { foundMarfa(folder: "/Users/mira/Work/marfa", name: "work", release: "0.0.151") }

    @Test func tryAgainUpdatesNoOtherMarfaThanTheOneAgreedTo() async throws {
        let marfa = FakeLocalMarfa()
        let flow = try await afterAFailedUpdate(marfa)
        let (work, older) = (work, try serverStatus(release: "0.0.151"))
        marfa.set { $0.status = .installed(work, older) }
        await flow.programs.readMarfa()

        await flow.tryAgain(using: FakeBrowser().open)

        #expect(flow.step == .thisMac)
        #expect(flow.offer == .update(work))
        #expect(marfa.calls == ["install programs", "upgrade"])
    }

    @Test func tryAgainGoesBackToTheMarfaAgreedToWhenAReadFoundAnother() async throws {
        let marfa = FakeLocalMarfa()
        let flow = try await afterAFailedUpdate(marfa)
        let (work, agreed) = (work, marfa.state.withLock { $0.status })
        let older = try serverStatus(release: "0.0.151")
        marfa.set { $0.status = .installed(work, older) }
        await flow.programs.readMarfa()
        #expect(flow.programs.thisMacMarfa.found == work)
        marfa.set { $0.another = agreed }

        await flow.tryAgain(using: FakeBrowser().open)

        #expect(marfa.state.withLock { $0.upgraded } == [foundMarfa().folder, foundMarfa().folder])
        #expect(flow.isUpdate)
    }

    // MARK: This Mac

    /// A folder that keeps what an install left, and the database of one that `served`.
    private func keptFolder(served: Bool) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "FoundMarfaTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let data = folder.appending(path: "data", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        try Data("MARFA_NAME=work\n".utf8).write(to: folder.appending(path: ".env"))
        if served { try Data("0.0.190\n".utf8).write(to: data.appending(path: "marfa.db.release")) }
        return folder
    }

    /// An install stopped before its service was there leaves its settings, and a Marfa that held nothing.
    @Test(arguments: [true, false])
    func setupSaysThatTheFolderHeldAMarfaOnlyWhenOneServed(served: Bool) async throws {
        let folder = try keptFolder(served: served)
        defer { try? FileManager.default.removeItem(at: folder) }
        let marfa = FakeLocalMarfa(status: .removedKeepingData)
        let flow = try await atThisMac(marfa)
        flow.programs.keptFolder = folder
        await flow.lookAtThisMac()

        guard case .install(let continuing?, let hasServed) = flow.offer else {
            Issue.record("offered \(flow.offer)")
            return
        }
        #expect(continuing.standardizedFileURL == folder.standardizedFileURL)
        #expect(hasServed == served)
    }

    @Test func setupGoesOnWithTheMarfaThatHomebrewsCommandRemoved() async throws {
        let folder = try keptFolder(served: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let found = foundMarfa(folder: folder.path(percentEncoded: false), name: "work", isFromHomebrew: true)
        let marfa = FakeLocalMarfa(status: .installed(found, try serverStatus()))
        let records = try ScratchDefaults.make("FoundMarfaTests")
        let programs = thisMac(marfa: marfa, records: records)
        await programs.readThisMac(open: nil)
        _ = await programs.askHomebrew(to: .remove)

        // The person runs the command in Terminal, and the app has quit since.
        marfa.set { $0.status = .notInstalled }
        let later = thisMac(marfa: marfa, records: records)
        await later.readMarfa()

        #expect(later.thisMacMarfa.folder?.standardizedFileURL == found.folder.standardizedFileURL)
    }

    @Test func thisMacShowsTheRealFolderAndLogAndKeepsWhereTheDataIsAfterARemoval() async throws {
        let folder = try keptFolder(served: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let found = foundMarfa(folder: folder.path(percentEncoded: false), name: "work")
        let marfa = FakeLocalMarfa(status: .installed(found, try serverStatus()))
        let records = try ScratchDefaults.make("FoundMarfaTests")
        let programs = thisMac(marfa: marfa, records: records)
        await programs.readThisMac(open: nil)
        #expect(programs.thisMacMarfa.folder == found.folder)
        #expect(programs.marfaLog == found.log)

        #expect(await programs.removeMarfa())
        #expect(programs.thisMacMarfa == .removed(found.folder, served: true))

        // Nothing else on this Mac says where the data is, and the app has quit since.
        marfa.set { $0.status = .notInstalled }
        let later = thisMac(marfa: marfa, records: records)
        await later.readMarfa()
        #expect(later.thisMacMarfa.folder?.standardizedFileURL == found.folder.standardizedFileURL)
        _ = await later.installMarfa()
        #expect(
            marfa.state.withLock { $0.installed }.map(\.serverFolder.standardizedFileURL)
                == [found.folder.standardizedFileURL])
    }

    @Test func thisMacShowsHowHomebrewRemovesItsMarfaAndRemovesNothing() async throws {
        let found = foundMarfa(isFromHomebrew: true)
        let marfa = FakeLocalMarfa(status: .installed(found, try serverStatus()))
        let programs = thisMac(marfa: marfa)
        await programs.readThisMac(open: nil)
        #expect(rows(programs, context()).isMarfaFromHomebrew)

        #expect(await programs.askHomebrew(to: .remove)?.command == "brew uninstall marfa")
        let closes = Closes()
        #expect(await !programs.removeMarfa(closingFirst: context(closes: closes).closeOpenMarfa))
        #expect(closes.count == 0)
        #expect(marfa.calls.isEmpty)

        await programs.stopMarfa()
        #expect(marfa.calls == ["stop"], "Homebrew's stops as any other does.")
    }

    /// The programs are no longer Homebrew's, so asking would act on them.
    @Test func homebrewIsNotAskedAboutAMarfaItNoLongerOwns() async throws {
        let marfa = FakeLocalMarfa(status: .installed(foundMarfa(isFromHomebrew: true), try serverStatus()))
        let programs = thisMac(marfa: marfa)
        await programs.readThisMac(open: nil)
        let own = try serverStatus()
        marfa.set { $0.status = .installed(own) }

        #expect(await programs.askHomebrew(to: .remove) == nil)
        #expect(marfa.calls.isEmpty)
        #expect(programs.changedSinceShown)
    }
}
