import Foundation
import MarfaInstall
import Testing

@testable import Setup

@MainActor
@Suite(.timeLimit(.minutes(1))) struct LocalProgramsTests {
    @Test func anInstallReportsEachStageInOrderAndEndsInstalled() async throws {
        let installer = SteppedInstaller()
        let programs = LocalPrograms(installer: installer)
        let made = try report()

        let run = Task { await programs.installMarfa() }
        await settle { programs.marfa == .installing(.downloading) }
        installer.send(.progress(.downloading(release: "0.0.137")))
        installer.send(.progress(.installing(release: "0.0.137")))
        await settle { programs.marfa == .installing(.installing) }
        installer.send(.progress(.starting))
        await settle { programs.marfa == .installing(.starting) }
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
        await settle { programs.marfa == .installing(.starting) }
        installer.send(.progress(.installing(release: nil)))
        installer.send(.finish(try report()))
        _ = await run.value
        await Task.yield()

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
        await settle { programs.isInstalling }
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
        await settle { programs.isInstalling }
        let second = Task { await programs.installMarfa() }
        installer.send(.finish(made))

        #expect(try await first.value.get() == made)
        #expect(try await second.value.get() == made)
        #expect(installer.installCount == 1)
    }

    // MARK: Quitting

    @Test func aQuitWhileMarfaInstallsAsksFirst() async throws {
        let installer = SteppedInstaller()
        let programs = LocalPrograms(installer: installer)
        let run = Task { await programs.installMarfa() }
        await settle { programs.isInstalling }
        var asked: [InstallQuitQuestion] = []
        var restAsked = false

        let quits = await programs.decideQuit {
            asked.append($0)
            return false
        } then: {
            restAsked = true
            return true
        }

        #expect(!quits)
        #expect(asked == [LocalPrograms.quitQuestion])
        #expect(!restAsked)
        #expect(!installer.wasCanceled)
        #expect(programs.isInstalling)
        installer.send(.finish(try report()))
        _ = await run.value
    }

    @Test func quitStopsTheInstallAndWaitsUntilItHasEnded() async throws {
        let installer = SteppedInstaller()
        let programs = LocalPrograms(installer: installer)
        let run = Task { await programs.installMarfa() }
        await settle { programs.isInstalling }
        var quitDecided = false

        let quit = Task {
            let quits = await programs.decideQuit { _ in
                true
            } then: {
                true
            }
            quitDecided = true
            return quits
        }
        await settle { installer.wasCanceled }
        // The install ends only at its next step, so the quit must still be waiting for it.
        #expect(!quitDecided)
        #expect(!installer.hasEnded)
        installer.send(.progress(.starting))

        #expect(await quit.value)
        #expect(installer.hasEnded)
        guard case .failure(let failure) = await run.value else {
            Issue.record("The install finished.")
            return
        }
        #expect(failure.kind == .canceled)
    }

    @Test func theInstallMovesOnWhileTheQuitQuestionIsOpen() async throws {
        let installer = SteppedInstaller()
        let programs = LocalPrograms(installer: installer)
        let run = Task { await programs.installMarfa() }
        await settle { programs.isInstalling }
        var seenWhileAsking: [LocalPrograms.MarfaWork] = []
        let finished = try report()

        let quits = await programs.decideQuit { _ in
            installer.send(.progress(.installing(release: nil)))
            await settle { programs.marfa == .installing(.installing) }
            installer.send(.finish(finished))
            await settle { !programs.isInstalling }
            seenWhileAsking.append(programs.marfa)
            return false
        } then: {
            true
        }

        #expect(!quits)
        #expect(seenWhileAsking.count == 1)
        guard case .installed? = seenWhileAsking.first else {
            Issue.record("The window did not see the install finish while the question was open.")
            return
        }
        _ = await run.value
    }

    @Test func dontQuitForTextKeepsTheInstallGoing() async throws {
        let installer = SteppedInstaller()
        let programs = LocalPrograms(installer: installer)
        let run = Task { await programs.installMarfa() }
        await settle { programs.isInstalling }

        let quits = await programs.decideQuit { _ in
            true
        } then: {
            false
        }

        #expect(!quits)
        #expect(!installer.wasCanceled)
        #expect(programs.isInstalling)
        installer.send(.finish(try report()))
        _ = await run.value
    }

    @Test func aQuitWithNoInstallAsksNothingMore() async {
        let programs = LocalPrograms(installer: SteppedInstaller())
        var asked = false

        let quits = await programs.decideQuit { _ in
            asked = true
            return false
        } then: {
            true
        }

        #expect(quits)
        #expect(!asked)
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
