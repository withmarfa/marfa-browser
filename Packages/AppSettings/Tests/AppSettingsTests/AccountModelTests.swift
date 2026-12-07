import AuthenticationServices
import BrowserCore
import Foundation
import Observation
import SwiftUI
import Testing

@testable import AppSettings

/// An account whose answers the test sets, and which records what it was asked.
@MainActor
@Observable
private final class FakeAccount: AccountControl {
    var account: AccountState? = AccountState(
        host: "mira.marfa.so", username: "mira", version: "0.0.133", reach: .reachable)
    var sizes = FileSizes(attachments: 640_000_000, opened: 1_200_000_000)
    var measureFailure: String?
    var clearFailure: String?
    var exportFailure: String?
    /// While set, an export waits until the test opens the gate or the export is cancelled.
    var holdsExports = false

    private(set) var refreshed = 0
    private(set) var cleared = 0
    private(set) var signedOut = 0
    private(set) var exportedTo: [URL] = []
    private(set) var exportsCancelled = 0
    private var gate: CheckedContinuation<Void, Never>?

    func refresh() async { refreshed += 1 }

    func measureFiles() async throws(AccountFailure) -> FileSizes {
        if let measureFailure { throw AccountFailure(reason: measureFailure) }
        return sizes
    }

    func clearOpenedFiles() async throws(AccountFailure) -> Int64 {
        if let clearFailure { throw AccountFailure(reason: clearFailure) }
        cleared += 1
        let freed = sizes.opened ?? 0
        sizes.opened = 0
        return freed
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

/// A clock the test moves by hand.
@MainActor
private final class Clock {
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    func advance(_ seconds: TimeInterval) { now += seconds }
}

@MainActor
struct AccountFilesTests {
    @Test func theSizesAreMeasuredFromTheCopy() async {
        let fake = FakeAccount()
        let model = AccountModel(control: fake, defaults: ScratchDefaults().defaults)
        #expect(model.sizes == .unmeasured, "A size not yet measured is unknown, never zero.")
        await model.refresh()
        #expect(fake.refreshed == 1)
        #expect(model.sizes == FileSizes(attachments: 640_000_000, opened: 1_200_000_000))
    }

    @Test func clearingOnlineActsAtOnceAndTheFigureFollows() async {
        let fake = FakeAccount()
        let model = AccountModel(control: fake, defaults: ScratchDefaults().defaults)
        await model.measure()

        await model.clear()

        #expect(!model.confirmingClear)
        #expect(fake.cleared == 1)
        #expect(model.sizes.opened == 0)
        #expect(model.sizes.attachments == 640_000_000, "Attachments are kept.")
        #expect(!model.isClearing)
    }

    @Test func clearingOfflineAsksFirst() async {
        let fake = FakeAccount()
        fake.account?.reach = .unreachable
        let model = AccountModel(control: fake, defaults: ScratchDefaults().defaults)
        await model.measure()

        await model.clear()
        #expect(model.confirmingClear)
        #expect(fake.cleared == 0)

        await model.clearNow()
        #expect(!model.confirmingClear)
        #expect(fake.cleared == 1)
        #expect(model.sizes.opened == 0)
    }

    @Test func aClearThatFailsSaysWhyAndMeasuresAgain() async {
        let fake = FakeAccount()
        fake.clearFailure = "The files couldn’t be removed."
        let model = AccountModel(control: fake, defaults: ScratchDefaults().defaults)

        await model.clear()

        #expect(model.filesProblem == "The files couldn’t be removed.")
        #expect(model.sizes.opened == 1_200_000_000)

        fake.clearFailure = nil
        await model.clear()
        #expect(model.filesProblem == nil)
        #expect(model.sizes.opened == 0)
    }

    @Test func aSizeThatCannotBeReadSaysWhyRatherThanZero() async {
        let fake = FakeAccount()
        fake.measureFailure = "The cache can’t be read."
        let model = AccountModel(control: fake, defaults: ScratchDefaults().defaults)
        await model.measure()
        #expect(model.sizes == .unmeasured)
        #expect(model.filesProblem == "The cache can’t be read.")
    }

    @Test func withNoMarfaOpenNothingIsMeasuredOrCleared() async {
        let fake = FakeAccount()
        fake.account = nil
        let model = AccountModel(control: fake, defaults: ScratchDefaults().defaults)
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

    @Test func anExportRunsInTheRowAndEndsAtItsFile() async {
        let fake = FakeAccount()
        fake.holdsExports = true
        let model = AccountModel(control: fake, defaults: ScratchDefaults().defaults)

        model.startExport(to: destination)
        #expect(model.export == .running)
        #expect(await eventually { fake.isHoldingAnExport })
        fake.openGate()
        await model.finishExport()

        #expect(model.export == .finished(destination))
        #expect(fake.exportedTo == [destination])
    }

    @Test func cancellingAnExportStopsItAndReturnsTheRowToExport() async {
        let fake = FakeAccount()
        fake.holdsExports = true
        let model = AccountModel(control: fake, defaults: ScratchDefaults().defaults)

        model.startExport(to: destination)
        #expect(await eventually { fake.isHoldingAnExport })
        model.cancelExport()
        await model.finishExport()

        #expect(model.export == .idle)
        #expect(fake.exportsCancelled == 1)
        #expect(fake.exportedTo.isEmpty)
    }

    @Test func anExportThatFailsSaysWhy() async {
        let fake = FakeAccount()
        fake.exportFailure = "The Marfa stopped answering."
        let model = AccountModel(control: fake, defaults: ScratchDefaults().defaults)

        model.startExport(to: destination)
        await model.finishExport()

        #expect(model.export == .failed("The Marfa stopped answering."))
    }

    @Test func anExportWaitsForTheMarfaToBeReachable() async {
        let fake = FakeAccount()
        fake.account?.reach = .unreachable
        let model = AccountModel(control: fake, defaults: ScratchDefaults().defaults)

        model.startExport(to: destination)
        await model.finishExport()

        #expect(!model.canReachMarfa)
        #expect(model.export == .idle)
        #expect(fake.exportedTo.isEmpty)
    }

    @Test func onlyOneExportRunsAtATime() async {
        let fake = FakeAccount()
        fake.holdsExports = true
        let model = AccountModel(control: fake, defaults: ScratchDefaults().defaults)

        model.startExport(to: destination)
        model.startExport(to: URL(filePath: "/tmp/other.tar"))
        #expect(await eventually { fake.isHoldingAnExport })
        fake.openGate()
        await model.finishExport()

        #expect(fake.exportedTo == [destination])
    }

    @Test func aNewExportIsNamedAfterTheMarfaAndTheDay() {
        let clock = Clock()
        let model = AccountModel(control: FakeAccount(), defaults: ScratchDefaults().defaults, now: { clock.now })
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

    @Test func choosingATimeAsksForTheFolderAndCancellingGoesBackToNever() async {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let model = AccountModel(control: FakeAccount(), defaults: scratch.defaults)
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
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AccountModel(control: FakeAccount(), defaults: scratch.defaults)

        await model.choose(.weekly) { folder }

        #expect(model.interval == .weekly)
        let next = AccountModel(control: FakeAccount(), defaults: scratch.defaults)
        #expect(next.interval == .weekly)
        #expect(next.folder?.standardizedFileURL.path == folder.standardizedFileURL.path)
    }

    @Test func changingTheTimeKeepsTheFolderAndNeverStops() async throws {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AccountModel(control: FakeAccount(), defaults: scratch.defaults)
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
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let fake = FakeAccount()
        let clock = Clock()
        let model = AccountModel(control: fake, defaults: scratch.defaults, now: { clock.now })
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
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let fake = FakeAccount()
        let model = AccountModel(control: fake, defaults: scratch.defaults)
        await model.choose(.daily) { folder }
        fake.account?.reach = .unreachable

        await model.exportIfDue()
        #expect(fake.exportedTo.isEmpty)

        fake.account?.reach = .reachable
        await model.exportIfDue()
        #expect(fake.exportedTo.count == 1)
    }

    @Test func aFailedExportSaysWhyAndTriesAgainAfterAQuarterOfAnHour() async throws {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let fake = FakeAccount()
        fake.exportFailure = "The disk is full."
        let clock = Clock()
        let model = AccountModel(control: fake, defaults: scratch.defaults, now: { clock.now })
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

    @Test func aFolderBookmarkComesBackAsTheSameFolder() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let bookmark = try #require(AccountModel.bookmark(for: folder))
        let resolved = try #require(AccountModel.resolve(bookmark))
        #expect(resolved.standardizedFileURL.path == folder.standardizedFileURL.path)
    }
}

@MainActor
struct AccountSignInTests {
    @Test func signingOutIsTheAppsOwnSignOut() async {
        let fake = FakeAccount()
        let model = AccountModel(control: fake, defaults: ScratchDefaults().defaults)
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
}

/// Waits until `condition` holds, and says whether it did before `timeout`.
@MainActor
private func eventually(timeout: Duration = .seconds(5), _ condition: () -> Bool) async -> Bool {
    let end = ContinuousClock.now + timeout
    while ContinuousClock.now < end {
        if condition() { return true }
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}
