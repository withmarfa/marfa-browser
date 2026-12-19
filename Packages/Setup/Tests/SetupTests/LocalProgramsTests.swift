import Foundation
import MarfaInstall
import TestSupport
import Testing

@testable import Setup

@MainActor
@Suite(.timeLimit(.minutes(1))) struct LocalProgramsTests {
    @Test func anInstallReportsEachStageInOrderAndEndsInstalled() async throws {
        let installer = SteppedInstaller()
        let programs = LocalPrograms(installer: installer)
        let made = try report()

        let run = Task { await programs.installMarfa() }
        try await reach { programs.marfa == .installing(.downloading) }
        installer.send(.progress(.downloading(release: "0.0.137")))
        installer.send(.progress(.installing(release: "0.0.137")))
        try await reach { programs.marfa == .installing(.installing) }
        installer.send(.progress(.starting))
        try await reach { programs.marfa == .installing(.starting) }
        installer.send(.finish(made))

        #expect(try await run.value.get() == made)
        #expect(programs.marfa == .installed(made))
        #expect(!programs.isInstalling)
    }

    @Test func aLateReportNeverMovesTheInstallBack() async throws {
        let installer = SteppedInstaller()
        let programs = LocalPrograms(installer: installer)

        let run = Task { await programs.installMarfa() }
        installer.send(.progress(.starting))
        try await reach { programs.marfa == .installing(.starting) }
        installer.send(.progress(.installing(release: nil)))
        installer.send(.finish(try report()))
        _ = await run.value
        await afterPendingTasks()

        #expect(programs.marfa == .installed(try report()))
    }

    @Test func aFailedInstallKeepsTheInstallersReason() async throws {
        let installer = SteppedInstaller()
        let programs = LocalPrograms(installer: installer)
        let failure = InstallFailure(
            stage: .starting, kind: .refused, exitStatus: 1,
            reason: "the server did not answer on port 8613\nsee the log", code: "install")

        let run = Task { await programs.installMarfa() }
        installer.send(.fail(failure))

        #expect(await run.value == .failure(failure))
        #expect(programs.marfa == .failed(failure))
        #expect(failure.summary == "the server did not answer on port 8613")
    }

    @Test func cancelStopsTheInstall() async throws {
        let installer = SteppedInstaller()
        let programs = LocalPrograms(installer: installer)

        let run = Task { await programs.installMarfa() }
        try await reach { programs.isInstalling }
        programs.cancelInstall()
        installer.send(.progress(.starting))

        guard case .failure(let failure) = await run.value else {
            Issue.record("The install finished.")
            return
        }
        #expect(failure.kind == .canceled)
    }

    @Test func aSecondAskWaitsForTheInstallUnderWay() async throws {
        let installer = SteppedInstaller()
        let programs = LocalPrograms(installer: installer)
        let made = try report()

        let first = Task { await programs.installMarfa() }
        try await reach { programs.isInstalling }
        let second = Task { await programs.installMarfa() }
        installer.send(.finish(made))

        #expect(try await first.value.get() == made)
        #expect(try await second.value.get() == made)
        #expect(installer.installCount == 1)
    }

    // MARK: Quitting

    @Test func aQuitWhileMarfaInstallsHasWorkToFinishAndAsksFirst() async throws {
        let installer = SteppedInstaller()
        let programs = LocalPrograms(installer: installer)
        let run = Task { await programs.installMarfa() }
        try await reach { programs.isInstalling }

        #expect(programs.hasWorkToFinish)
        #expect(programs.quitQuestion == LocalPrograms.quitQuestion)
        #expect(!installer.wasCanceled)
        installer.send(.finish(try report()))
        _ = await run.value
    }

    @Test func stoppingWorkStopsTheInstallAndWaitsUntilItHasEnded() async throws {
        let installer = SteppedInstaller()
        let programs = LocalPrograms(installer: installer)
        let run = Task { await programs.installMarfa() }
        try await reach { programs.isInstalling }
        var stopped = false

        let stop = Task {
            await programs.stopWork()
            stopped = true
        }
        try await reach { installer.wasCanceled }
        // The install ends only at its next step, so the stop must still be waiting for it.
        #expect(!stopped)
        #expect(!installer.hasEnded)
        installer.send(.progress(.starting))

        await stop.value
        #expect(installer.hasEnded)
        guard case .failure(let failure) = await run.value else {
            Issue.record("The install finished.")
            return
        }
        #expect(failure.kind == .canceled)
    }

    @Test func withNoInstallThereIsNothingToFinishAndNothingToAsk() {
        let programs = LocalPrograms(installer: SteppedInstaller())

        #expect(!programs.hasWorkToFinish)
        #expect(programs.quitQuestion == nil)
    }

    @Test func theQuitQuestionIsInTheCatalog() {
        let question = LocalPrograms.quitQuestion
        #expect(question.title == "Stop installing Marfa and quit?")
        #expect(question.quit == "Quit")
        #expect(question.dontQuit == "Don’t Quit")
        #expect(!question.message.isEmpty)
    }

    @Test func aBuildThatMayNotInstallInstallsNothing() async {
        let programs = LocalPrograms(installer: nil)

        guard case .failure(let failure) = await programs.installMarfa() else {
            Issue.record("A build with no installer installed.")
            return
        }
        #expect(failure.kind == .notStarted)
        #expect(programs.marfa == .idle)
        #expect(programs.configuration == nil)
    }

    @Test func aTestRootNeedsAllThreeSettings() throws {
        let environment = [
            "MARFA_INSTALL_TEST_ROOT": "/Users/me/.mi-a7bf97", "MARFA_INSTALL_TEST_NAME": "mitest-a7bf97",
            "MARFA_INSTALL_TEST_PORT": "18301",
        ]
        let configuration = try #require(LocalPrograms.testConfiguration(environment: environment))

        #expect(configuration.programs.path(percentEncoded: false) == "/Users/me/.mi-a7bf97/bin/")
        #expect(configuration.serverFolder.path(percentEncoded: false) == "/Users/me/.mi-a7bf97/marfa-server/")
        #expect(configuration.name == "mitest-a7bf97")
        #expect(configuration.port == 18301)
        #expect(!configuration.autostart)
        #expect(configuration.requireReleaseProof)
        let unchecked = configuration.requiringProof(false)
        #expect(!unchecked.requireReleaseProof)
        #expect(unchecked.requiringProof(true) == configuration)
        for missing in environment.keys {
            #expect(LocalPrograms.testConfiguration(environment: environment.filter { $0.key != missing }) == nil)
        }
        #expect(
            LocalPrograms.testConfiguration(environment: environment.merging(["MARFA_INSTALL_TEST_PORT": "x"]) { $1 })
                == nil)
    }

    @Test(arguments: [
        ("/Applications/Marfa Browser.app", true),
        ("/Applications/Marfa Browser.app/", true),
        ("/Users/me/Applications/Marfa Browser.app", true),
        ("/Users/me/Downloads/Marfa Browser.app", false),
        ("/Applications/Utilities/Marfa Browser.app", false),
        ("/Volumes/Marfa Browser/Marfa Browser.app", false),
    ])
    func theAppMustBeInAnApplicationsFolder(path: String, isIn: Bool) {
        let home = URL(filePath: "/Users/me", directoryHint: .isDirectory)
        #expect(LocalPrograms.isInApplications(URL(filePath: path, directoryHint: .isDirectory), home: home) == isIn)
    }
}
