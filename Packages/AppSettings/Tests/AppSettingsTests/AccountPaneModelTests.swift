import AuthenticationServices
import BrowserCore
import Foundation
import Observation
import SwiftUI
import TestSupport
import Testing

@testable import AppSettings

/// An account whose answers the test sets, and which records what it was asked.
@MainActor
@Observable
final class FakeAccount: AccountControl {
    var account: AccountState? = AccountState(
        host: "mira.marfa.so", username: "mira", version: "0.0.133", reach: .reachable)
    var sizes = FileSizes(attachments: 640_000_000, opened: 1_200_000_000)
    var copy = CopySize(items: 4_812, bytes: 312_000_000)
    var copyFailure: String?
    private(set) var copiesMeasured = 0
    var measureFailure: String?
    var clearFailure: String?
    var exportFailure: String?
    /// While set, an export waits until the test opens the gate or the export is cancelled.
    var holdsExports = false
    /// While set, a refresh waits until the test lets it go.
    var holdsRefreshes = false

    private(set) var refreshed = 0
    private(set) var cleared = 0
    private(set) var signedOut = 0
    private(set) var exportedTo: [URL] = []
    private(set) var exportsCancelled = 0
    private var gate: CheckedContinuation<Void, Never>?
    private var heldRefreshes: [CheckedContinuation<Void, Never>] = []

    func refresh() async {
        refreshed += 1
        if holdsRefreshes { await withCheckedContinuation { heldRefreshes.append($0) } }
    }

    var refreshesHeld: Int { heldRefreshes.count }

    func releaseFirstRefresh() {
        guard !heldRefreshes.isEmpty else { return }
        heldRefreshes.removeFirst().resume()
    }

    func measureFiles() async throws(AccountFailure) -> FileSizes {
        if let measureFailure { throw AccountFailure(reason: measureFailure) }
        return sizes
    }

    func measureCopy() async throws(AccountFailure) -> CopySize {
        copiesMeasured += 1
        if let copyFailure { throw AccountFailure(reason: copyFailure) }
        return copy
    }

    func clearOpenedFiles() async throws(AccountFailure) -> Int64 {
        if let clearFailure { throw AccountFailure(reason: clearFailure) }
        cleared += 1
        let freed = sizes.opened ?? 0
        sizes.opened = 0
        return freed
    }

    private(set) var downloadsStarted = 0

    func downloadAgain() {
        downloadsStarted += 1
        account?.download = .running
    }

    func signOut() async { signedOut += 1 }

    func allowMore(using session: WebAuthenticationSession) async throws(AccountFailure) {}

    func exportEverything(to destination: URL) async throws(AccountFailure) {
        if holdsExports {
            await withTaskCancellationHandler {
                await withCheckedContinuation { gate = $0 }
            } onCancel: {
                Task { @MainActor in self.openGate() }
            }
        }
        if Task.isCancelled {
            exportsCancelled += 1
            throw AccountFailure(reason: "Cancelled.")
        }
        if let exportFailure { throw AccountFailure(reason: exportFailure) }
        exportedTo.append(destination)
    }

    func openGate() {
        gate?.resume()
        gate = nil
    }

    var isHoldingAnExport: Bool { gate != nil }
}

/// The instance ID of the Marfa open, which the test changes to switch Marfa.
@MainActor
private final class OpenMarfa {
    var id: String?
    init(_ id: String?) { self.id = id }
}

/// A clock the test moves by hand.
@MainActor
private final class Clock {
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    func advance(_ seconds: TimeInterval) { now += seconds }
}

@MainActor
struct AccountFilesTests {
    @Test func theSizesAreMeasuredFromTheCopy() async throws {
        let fake = FakeAccount()
        let model = AccountPaneModel(
            control: fake, instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"))
        #expect(model.sizes == .unmeasured, "A size not yet measured is unknown, never zero.")
        await model.refresh()
        #expect(fake.refreshed == 1)
        #expect(model.sizes == FileSizes(attachments: 640_000_000, opened: 1_200_000_000))
    }

    @Test func theCopyIsUnmeasuredUntilItIsMeasuredAndThenShowsItsItemsAndBytes() async throws {
        let fake = FakeAccount()
        let model = AccountPaneModel(
            control: fake, instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"))
        #expect(model.copySize == nil, "A size not yet measured is unknown, never zero.")
        #expect(!model.isMeasuringCopy)

        await model.refresh()

        #expect(model.copySize == CopySize(items: 4_812, bytes: 312_000_000))
        #expect(!model.isMeasuringCopy)
    }

    @Test func aCopyThatCannotBeReadShowsNoSizeRatherThanAWrongOne() async throws {
        let fake = FakeAccount()
        let model = AccountPaneModel(
            control: fake, instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"))
        await model.measureCopy()
        #expect(model.copySize != nil)

        fake.copyFailure = "The copy can’t be read."
        await model.measureCopy()

        #expect(model.copySize == nil)
        #expect(!model.isMeasuringCopy)
    }

    @Test func theCopyIsMeasuredAgainAfterClear() async throws {
        let fake = FakeAccount()
        let model = AccountPaneModel(
            control: fake, instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"))
        await model.measureCopy()
        fake.copy = CopySize(items: 4_812, bytes: 300_000_000)

        await model.clearNow()

        #expect(model.copySize?.bytes == 300_000_000)
        #expect(fake.copiesMeasured == 2)
    }

    @Test func withNoMarfaOpenTheCopyIsNotMeasured() async throws {
        let fake = FakeAccount()
        let model = AccountPaneModel(
            control: fake, instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"))
        await model.measureCopy()
        fake.account = nil

        await model.measureCopy()

        #expect(model.copySize == nil)
        #expect(fake.copiesMeasured == 1)
    }

    @Test func clearingOnlineActsAtOnceAndTheFigureFollows() async throws {
        let fake = FakeAccount()
        let model = AccountPaneModel(
            control: fake, instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"))
        await model.measure()

        await model.clear()

        #expect(!model.confirmingClear)
        #expect(fake.cleared == 1)
        #expect(model.sizes.opened == 0)
        #expect(model.sizes.attachments == 640_000_000, "Attachments are kept.")
        #expect(!model.isClearing)
    }

    @Test func clearingOfflineAsksFirst() async throws {
        let fake = FakeAccount()
        fake.account?.reach = .unreachable
        let model = AccountPaneModel(
            control: fake, instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"))
        await model.measure()

        await model.clear()
        #expect(model.confirmingClear)
        #expect(fake.cleared == 0)

        await model.clearNow()
        #expect(!model.confirmingClear)
        #expect(fake.cleared == 1)
        #expect(model.sizes.opened == 0)
    }

    @Test func aClearThatFailsSaysWhyAndMeasuresAgain() async throws {
        let fake = FakeAccount()
        fake.clearFailure = "The files couldn’t be removed."
        let model = AccountPaneModel(
            control: fake, instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"))

        await model.clear()

        #expect(model.filesProblem == "The files couldn’t be removed.")
        #expect(model.sizes.opened == 1_200_000_000)

        fake.clearFailure = nil
        await model.clear()
        #expect(model.filesProblem == nil)
        #expect(model.sizes.opened == 0)
    }

    @Test func aSizeThatCannotBeReadSaysWhyRatherThanZero() async throws {
        let fake = FakeAccount()
        fake.measureFailure = "The cache can’t be read."
        let model = AccountPaneModel(
            control: fake, instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"))
        await model.measure()
        #expect(model.sizes == .unmeasured)
        #expect(model.filesProblem == "The cache can’t be read.")
    }

    @Test func aSizeIsMeasuringOnlyWhileAMeasureRuns() async throws {
        let fake = FakeAccount()
        fake.account?.isFilling = true
        fake.sizes = .unmeasured
        let model = AccountPaneModel(
            control: fake, instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"))
        await model.refresh()
        #expect(model.sizes == .unmeasured)
        #expect(!model.isMeasuring, "A copy that has not measured is not shown measuring for ever.")
        #expect(!model.isRefreshing)
    }

    @Test func aRefreshThatEndsWhileAnotherRunsLeavesTheSpinnerOn() async throws {
        let fake = FakeAccount()
        fake.holdsRefreshes = true
        let model = AccountPaneModel(
            control: fake, instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"))
        let first = Task { await model.refresh() }
        #expect(await eventually { fake.refreshesHeld == 1 })
        let second = Task { await model.refresh() }
        #expect(await eventually { fake.refreshesHeld == 2 })

        fake.releaseFirstRefresh()
        await first.value
        #expect(model.isRefreshing, "The first refresh to end cleared the spinner of the one still running.")

        fake.releaseFirstRefresh()
        await second.value
        #expect(!model.isRefreshing)
        #expect(!model.isMeasuring)
    }

    @Test func theSizesAreMeasuredAgainWhenTheFillEnds() async throws {
        let fake = FakeAccount()
        fake.account?.isFilling = true
        fake.sizes = .unmeasured
        let model = AccountPaneModel(
            control: fake, instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"))
        await model.refresh()

        let filling = fake.account
        fake.sizes = FileSizes(attachments: 640_000_000, opened: 1_200_000_000)
        fake.account?.isFilling = false
        await model.accountChanged(from: filling, to: fake.account)

        #expect(model.sizes == FileSizes(attachments: 640_000_000, opened: 1_200_000_000))
    }

    @Test func theMarfaIsAskedAgainOnceItCanBeReached() async throws {
        let fake = FakeAccount()
        fake.account?.reach = .unreachable
        let model = AccountPaneModel(
            control: fake, instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"))
        let unreachable = fake.account
        fake.account?.reach = .reachable

        await model.accountChanged(from: unreachable, to: fake.account)
        #expect(fake.refreshed == 1)

        let reachable = fake.account
        fake.account?.unsent = 2
        await model.accountChanged(from: reachable, to: fake.account)
        #expect(fake.refreshed == 1, "A change that is not a new reach asks nothing.")
    }

    @Test func withNoMarfaOpenNothingIsMeasuredOrCleared() async throws {
        let fake = FakeAccount()
        fake.account = nil
        let model = AccountPaneModel(
            control: fake, instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"))
        await model.measure()
        await model.clear()
        await model.clearNow()
        #expect(model.sizes == .unmeasured)
        #expect(fake.cleared == 0)
        #expect(!model.confirmingClear)
    }
}

@MainActor
struct AccountExportTests {
    private let destination = URL(filePath: "/tmp/mira.tar")

    @Test func anExportRunsInTheRowAndEndsAtItsFile() async throws {
        let fake = FakeAccount()
        fake.holdsExports = true
        let model = AccountPaneModel(
            control: fake, instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"))

        model.startExport(to: destination)
        #expect(model.export == .running)
        #expect(await eventually { fake.isHoldingAnExport })
        fake.openGate()
        await model.finishExport()

        #expect(model.export == .finished(destination))
        #expect(fake.exportedTo == [destination])
        #expect(fake.copiesMeasured == 1, "The copy is measured again after an export.")
    }

    @Test func cancellingAnExportStopsItAndReturnsTheRowToExport() async throws {
        let fake = FakeAccount()
        fake.holdsExports = true
        let model = AccountPaneModel(
            control: fake, instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"))

        model.startExport(to: destination)
        #expect(await eventually { fake.isHoldingAnExport })
        model.cancelExport()
        await model.finishExport()

        #expect(model.export == .idle)
        #expect(fake.exportsCancelled == 1)
        #expect(fake.exportedTo.isEmpty)
    }

    @Test func anExportThatFailsSaysWhy() async throws {
        let fake = FakeAccount()
        fake.exportFailure = "The Marfa stopped answering."
        let model = AccountPaneModel(
            control: fake, instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"))

        model.startExport(to: destination)
        await model.finishExport()

        #expect(model.export == .failed("The Marfa stopped answering."))
    }

    /// The download belongs to the account, so a second window's model shows it running and starts no other.
    @Test func aDownloadOutlivesTheSettingsThatStartedItAndStartsOnce() async throws {
        let fake = FakeAccount()
        let defaults = try ScratchDefaults.make("AppSettingsTests")
        AccountPaneModel(control: fake, instanceID: { "a" }, defaults: defaults).downloadAgain()
        let again = AccountPaneModel(control: fake, instanceID: { "a" }, defaults: defaults)

        #expect(again.account?.download == .running)
        again.downloadAgain()
        #expect(fake.downloadsStarted == 1)

        fake.account?.download = .idle
        #expect(again.canDownloadAgain)
    }

    @Test(arguments: [
        AccountState(host: "mira.marfa.so", reach: .unreachable),
        AccountState(host: "mira.marfa.so", reach: .signInRefused),
        AccountState(host: "mira.marfa.so", reach: .reachable, isFilling: true),
        AccountState(host: "mira.marfa.so", reach: .reachable, download: .startsOver),
        AccountState(host: "mira.marfa.so", reach: .reachable, isAllowingMore: true),
        AccountState(host: "mira.marfa.so", reach: .reachable, isSigningOut: true),
    ])
    func aDownloadStartsOnlyWhenTheMarfaAnswersAndNothingElseIsUnderWay(account: AccountState) throws {
        let fake = FakeAccount()
        fake.account = account
        let model = AccountPaneModel(
            control: fake, instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"))

        model.downloadAgain()

        #expect(!model.canDownloadAgain)
        #expect(fake.downloadsStarted == 0)
    }

    @Test func anExportWaitsForTheMarfaToBeReachable() async throws {
        let fake = FakeAccount()
        fake.account?.reach = .unreachable
        let model = AccountPaneModel(
            control: fake, instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"))

        model.startExport(to: destination)
        await model.finishExport()

        #expect(!model.canReachMarfa)
        #expect(model.export == .failed(Words.whenReachable.string), "An export asked for is never dropped silently.")
        #expect(fake.exportedTo.isEmpty)
    }

    @Test func aRefusedSignInSaysSoRatherThanCantReach() async throws {
        let fake = FakeAccount()
        fake.account?.reach = .signInRefused
        let model = AccountPaneModel(
            control: fake, instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"))

        #expect(model.marfaUnavailable == Words.whenSignInAccepted.string)
        model.startExport(to: destination)
        #expect(model.export == .failed(Words.whenSignInAccepted.string))
        #expect(fake.exportedTo.isEmpty)
    }

    @Test func onlyOneExportRunsAtATime() async throws {
        let fake = FakeAccount()
        fake.holdsExports = true
        let model = AccountPaneModel(
            control: fake, instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"))

        model.startExport(to: destination)
        model.startExport(to: URL(filePath: "/tmp/other.tar"))
        #expect(await eventually { fake.isHoldingAnExport })
        fake.openGate()
        await model.finishExport()

        #expect(fake.exportedTo == [destination])
    }

    @Test func aNewExportIsNamedAfterTheMarfaAndTheDay() throws {
        let clock = Clock()
        let model = AccountPaneModel(
            control: FakeAccount(), instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"),
            now: { clock.now })
        #expect(model.suggestedName() == "mira.marfa.so 2027-01-15.tar")
    }
}

@MainActor
struct AccountScheduleTests {
    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "account-exports-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test func choosingATimeAsksForTheFolderAndCancellingGoesBackToNever() async throws {
        let scratch = try ScratchDefaults.make("AppSettingsTests")
        let model = AccountPaneModel(control: FakeAccount(), instanceID: { "a" }, defaults: scratch)
        var asked = 0

        await model.choose(.daily) {
            asked += 1
            return nil
        }

        #expect(asked == 1)
        #expect(model.interval == .never)
        #expect(model.folder == nil)
    }

    @Test func theTimeAndTheFolderAreKeptForTheNextLaunch() async throws {
        let scratch = try ScratchDefaults.make("AppSettingsTests")
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AccountPaneModel(control: FakeAccount(), instanceID: { "a" }, defaults: scratch)

        await model.choose(.weekly) { folder }

        #expect(model.interval == .weekly)
        let next = AccountPaneModel(control: FakeAccount(), instanceID: { "a" }, defaults: scratch)
        #expect(next.interval == .weekly)
        #expect(next.folder?.standardizedFileURL.path == folder.standardizedFileURL.path)
    }

    @Test func changingTheTimeKeepsTheFolderAndNeverStops() async throws {
        let scratch = try ScratchDefaults.make("AppSettingsTests")
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AccountPaneModel(control: FakeAccount(), instanceID: { "a" }, defaults: scratch)
        await model.choose(.daily) { folder }

        await model.choose(.weekly) {
            Issue.record("Changing the time asked for the folder again.")
            return nil
        }
        #expect(model.interval == .weekly)

        await model.choose(.never) { nil }
        #expect(model.interval == .never)
        #expect(!model.isExportDue)
    }

    @Test func anExportIsDueOnceItsTimeHasComeAndReplacesTheLastInTheFolder() async throws {
        let scratch = try ScratchDefaults.make("AppSettingsTests")
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let fake = FakeAccount()
        let clock = Clock()
        let model = AccountPaneModel(control: fake, instanceID: { "a" }, defaults: scratch, now: { clock.now })
        await model.choose(.daily) { folder }

        #expect(model.isExportDue, "The first export is due at once.")
        await model.exportIfDue()
        #expect(fake.exportedTo.map(\.lastPathComponent) == ["mira.marfa.so.tar"])
        #expect(model.lastExport == clock.now)
        #expect(model.export == .idle)

        clock.advance(23 * 60 * 60)
        await model.exportIfDue()
        #expect(fake.exportedTo.count == 1)

        clock.advance(60 * 60)
        await model.exportIfDue()
        #expect(fake.exportedTo.count == 2)
    }

    @Test func anExportWaitsWhileTheMarfaCannotBeReached() async throws {
        let scratch = try ScratchDefaults.make("AppSettingsTests")
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let fake = FakeAccount()
        let model = AccountPaneModel(control: fake, instanceID: { "a" }, defaults: scratch)
        await model.choose(.daily) { folder }
        fake.account?.reach = .unreachable

        await model.exportIfDue()
        #expect(fake.exportedTo.isEmpty)

        fake.account?.reach = .reachable
        await model.exportIfDue()
        #expect(fake.exportedTo.count == 1)
    }

    @Test func aFailedExportSaysWhyAndTriesAgainAfterAQuarterOfAnHour() async throws {
        let scratch = try ScratchDefaults.make("AppSettingsTests")
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let fake = FakeAccount()
        fake.exportFailure = "The disk is full."
        let clock = Clock()
        let model = AccountPaneModel(control: fake, instanceID: { "a" }, defaults: scratch, now: { clock.now })
        await model.choose(.daily) { folder }

        await model.exportIfDue()
        #expect(model.scheduleProblem == "The disk is full.")
        #expect(model.lastExport == nil)

        fake.exportFailure = nil
        clock.advance(14 * 60)
        #expect(!model.isExportDue)
        clock.advance(60)
        await model.exportIfDue()
        #expect(fake.exportedTo.count == 1)
        #expect(model.scheduleProblem == nil)
    }

    @Test func eachMarfaKeepsItsOwnLastExportAndTakesItsOwnTurnAfterASwitch() async throws {
        let scratch = try ScratchDefaults.make("AppSettingsTests")
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let fake = FakeAccount()
        let clock = Clock()
        let open = OpenMarfa("a")
        let model = AccountPaneModel(
            control: fake, instanceID: { open.id }, defaults: scratch, now: { clock.now })
        await model.choose(.weekly) { folder }

        await model.exportIfDue()
        let firstExport = clock.now
        #expect(model.lastExport == firstExport)
        #expect(!model.isExportDue)

        clock.advance(60 * 60)
        open.id = "b"
        #expect(model.lastExport == nil, "A Marfa that never exported shows no time.")
        #expect(model.isExportDue, "The other Marfa's export does not hold this one back.")
        await model.exportIfDue()
        #expect(fake.exportedTo.count == 2)
        #expect(model.lastExport == clock.now)

        open.id = "a"
        #expect(model.lastExport == firstExport)
        #expect(!model.isExportDue)
        clock.advance(7 * 24 * 60 * 60)
        #expect(model.isExportDue, "The first Marfa is due on the interval from its own last export.")
    }

    @Test func oneMarfasFailedAttemptDoesNotDelayAnothersExport() async throws {
        let scratch = try ScratchDefaults.make("AppSettingsTests")
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let fake = FakeAccount()
        let clock = Clock()
        let open = OpenMarfa("a")
        let model = AccountPaneModel(
            control: fake, instanceID: { open.id }, defaults: scratch, now: { clock.now })
        await model.choose(.daily) { folder }
        fake.exportFailure = "The disk is full."
        await model.exportIfDue()
        #expect(!model.isExportDue, "The Marfa that failed waits to try again.")

        open.id = "b"
        fake.exportFailure = nil
        #expect(model.isExportDue)
        await model.exportIfDue()
        #expect(fake.exportedTo.count == 1)
        #expect(model.lastExport == clock.now)
    }

    @Test func noMarfaOpenMeansNoExportAndNoTime() async throws {
        let scratch = try ScratchDefaults.make("AppSettingsTests")
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AccountPaneModel(control: FakeAccount(), instanceID: { nil }, defaults: scratch)
        await model.choose(.daily) { folder }
        #expect(!model.isExportDue)
        #expect(model.lastExport == nil)
    }

    @Test func anAutomaticExportKeepsTheResultOfTheExportThePersonAskedFor() async throws {
        let scratch = try ScratchDefaults.make("AppSettingsTests")
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let fake = FakeAccount()
        let model = AccountPaneModel(control: fake, instanceID: { "a" }, defaults: scratch)
        let destination = folder.appending(path: "mine.tar")
        model.startExport(to: destination)
        await model.finishExport()
        await model.choose(.daily) { folder }

        await model.exportIfDue()

        #expect(fake.exportedTo.count == 2)
        #expect(model.export == .finished(destination))
        #expect(!model.isExportingAutomatically)
    }

    @Test func anExportAskedForDuringAnAutomaticOneWaitsThenRuns() async throws {
        let scratch = try ScratchDefaults.make("AppSettingsTests")
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let fake = FakeAccount()
        fake.holdsExports = true
        let model = AccountPaneModel(control: fake, instanceID: { "a" }, defaults: scratch)
        await model.choose(.daily) { folder }
        let automatic = Task { await model.exportIfDue() }
        #expect(await eventually { fake.isHoldingAnExport })
        #expect(model.isExportingAutomatically)
        #expect(model.export == .idle)

        let destination = folder.appending(path: "mine.tar")
        model.startExport(to: destination)
        #expect(model.export == .waiting)
        fake.openGate()
        await automatic.value
        #expect(await eventually { fake.isHoldingAnExport })
        #expect(model.export == .running)
        fake.openGate()
        await model.finishExport()

        #expect(model.export == .finished(destination))
        #expect(fake.exportedTo.map(\.lastPathComponent) == ["mira.marfa.so.tar", "mine.tar"])
    }

    @Test func cancellingAnExportThatWaitsForTheAutomaticOneStopsOnlyIt() async throws {
        let scratch = try ScratchDefaults.make("AppSettingsTests")
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let fake = FakeAccount()
        fake.holdsExports = true
        let model = AccountPaneModel(control: fake, instanceID: { "a" }, defaults: scratch)
        await model.choose(.daily) { folder }
        let automatic = Task { await model.exportIfDue() }
        #expect(await eventually { fake.isHoldingAnExport })

        model.startExport(to: folder.appending(path: "mine.tar"))
        model.cancelExport()
        #expect(model.export == .idle)
        fake.openGate()
        await automatic.value
        await model.finishExport()

        #expect(fake.exportedTo.map(\.lastPathComponent) == ["mira.marfa.so.tar"])
        #expect(model.export == .idle)
    }

    @Test func cancellingTheAutomaticExportStopsIt() async throws {
        let scratch = try ScratchDefaults.make("AppSettingsTests")
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let fake = FakeAccount()
        fake.holdsExports = true
        let model = AccountPaneModel(control: fake, instanceID: { "a" }, defaults: scratch)
        await model.choose(.daily) { folder }
        let automatic = Task { await model.exportIfDue() }
        #expect(await eventually { fake.isHoldingAnExport })

        model.cancelAutomaticExport()
        await automatic.value

        #expect(fake.exportsCancelled == 1)
        #expect(!model.isExportingAutomatically)
        #expect(model.scheduleProblem == nil)
    }

    @Test func aFolderThatCantBeFoundKeepsTheTimeSaysSoAndIsUsedOnceItIsBack() async throws {
        let scratch = try ScratchDefaults.make("AppSettingsTests")
        scratch.set(ExportInterval.daily.rawValue, forKey: "settings.account.exportInterval")
        scratch.set(Data("not a bookmark".utf8), forKey: "settings.account.exportFolder")
        let fake = FakeAccount()
        let model = AccountPaneModel(control: fake, instanceID: { "a" }, defaults: scratch)

        #expect(model.interval == .daily, "A folder that can't be found never turns the schedule off.")
        #expect(model.folder == nil)
        #expect(model.folderMissing)
        await model.exportIfDue()
        #expect(fake.exportedTo.isEmpty)

        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let bookmark: Data = try #require(AccountPaneModel.bookmark(for: folder))
        scratch.set(bookmark, forKey: "settings.account.exportFolder")
        await model.exportIfDue()

        #expect(!model.folderMissing)
        #expect(fake.exportedTo.count == 1)
    }

    @Test func aFolderThatMovedIsFoundAndItsBookmarkIsRenewedWithItsScope() throws {
        let scratch = try ScratchDefaults.make("AppSettingsTests")
        let folder = try folder()
        let moved = folder.deletingLastPathComponent().appending(path: "Moved \(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.removeItem(at: moved)
        }
        let bookmark = try #require(AccountPaneModel.bookmark(for: folder))
        try FileManager.default.moveItem(at: folder, to: moved)
        scratch.set(bookmark, forKey: "settings.account.exportFolder")

        let model = AccountPaneModel(control: FakeAccount(), instanceID: { "a" }, defaults: scratch)

        #expect(model.folder?.standardizedFileURL.path == moved.standardizedFileURL.path)
        let renewed = try #require(scratch.data(forKey: "settings.account.exportFolder"))
        #expect(renewed != bookmark, "The bookmark of a folder that moved was not renewed.")
        var stale = false
        let resolved = try URL(
            resolvingBookmarkData: renewed, options: .withSecurityScope, bookmarkDataIsStale: &stale)
        #expect(resolved.standardizedFileURL.path == moved.standardizedFileURL.path)
        #expect(!stale)
    }

    @Test func aFolderBookmarkComesBackAsTheSameFolder() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let bookmark = try #require(AccountPaneModel.bookmark(for: folder))
        let resolved = try #require(AccountPaneModel.resolve(bookmark))
        #expect(resolved.standardizedFileURL.path == folder.standardizedFileURL.path)
    }
}

@MainActor
struct AccountSignInTests {
    @Test func signingOutIsTheAppsOwnSignOut() async throws {
        let fake = FakeAccount()
        let model = AccountPaneModel(
            control: fake, instanceID: { "a" }, defaults: try ScratchDefaults.make("AppSettingsTests"))
        await model.signOut()
        #expect(fake.signedOut == 1)
    }

    @Test func allowMoreIsOfferedOnlyToASignInThatLacksSomething() {
        let short = AccountPermissions(held: 12, total: 14, notAllowed: ["a", "b"], holder: .signIn)
        let whole = AccountPermissions(held: 14, total: 14, notAllowed: [], holder: .signIn)
        let key = AccountPermissions(held: 12, total: 14, notAllowed: ["a", "b"], holder: .key)
        #expect(short.canAllowMore)
        #expect(!whole.canAllowMore)
        #expect(!key.canAllowMore, "A key can't be widened by signing in.")
    }

    @Test func aSignInThatLacksOnlyItemAccessHoldsEveryPermissionAndStillOffersMore() {
        let permissions = AccountPermissions(
            held: 14, total: 14, notAllowed: [], lacksItemAccess: true, holder: .signIn)
        #expect(permissions.isShort)
        #expect(permissions.canAllowMore)
    }
}
