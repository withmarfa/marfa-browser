import AuthenticationServices
import BrowserCore
import Foundation
import Observation
import SwiftUI

/// How often the Marfa is exported on its own.
public enum ExportInterval: String, CaseIterable, Sendable, Hashable {
    case never, daily, weekly

    /// The time between two exports, or `nil` for never.
    var seconds: TimeInterval? {
        switch self {
        case .never: nil
        case .daily: 24 * 60 * 60
        case .weekly: 7 * 24 * 60 * 60
        }
    }
}

/// The Account pane: what it shows of the Marfa and this Mac's copy, and what its buttons do.
///
/// Everything comes from ``AccountControl``, which the data layer answers through the package. The model adds only
/// what the pane itself decides: when to ask first, the state of an export, and when an export is due.
@MainActor
@Observable
public final class AccountPaneModel {
    /// Where an export the person asked for stands.
    enum Transfer: Sendable, Hashable {
        case idle
        /// It waits for the automatic export under way, and starts when that ends.
        case waiting
        case running
        /// The archive is whole at this file.
        case finished(URL)
        /// It stopped, for this reason, and left the destination as it was.
        case failed(String)
    }

    /// The bytes of the files kept on this Mac, each `nil` until measured.
    private(set) var sizes: FileSizes = .unmeasured
    /// The items and bytes of the copy's store, or `nil` until measured and when the read failed.
    private(set) var copySize: CopySize?
    /// Whether the copy's store is being measured.
    var isMeasuringCopy: Bool { measuringCopy > 0 }
    /// Whether the files are being measured.
    var isMeasuring: Bool { measuring > 0 }
    /// Whether the Marfa is being asked what only it can say, such as what a key holds.
    var isRefreshing: Bool { refreshing > 0 }
    /// Why the sizes or the last Clear failed, until the next try.
    private(set) var filesProblem: String?
    private(set) var isClearing = false
    /// Whether Clear waits for the person to confirm it, because the files can't be fetched again now.
    var confirmingClear = false

    /// The export the person asked for.
    ///
    /// An automatic export never changes it.
    private(set) var export: Transfer = .idle
    /// Whether an automatic export is under way.
    private(set) var isExportingAutomatically = false

    private(set) var interval: ExportInterval
    /// The folder exports go to on their own, or `nil` when none was chosen or the chosen one can't be found.
    private(set) var folder: URL?
    /// Why the last export on its own failed, until one succeeds.
    private(set) var scheduleProblem: String?

    private(set) var isAllowing = false
    /// Why the last Allow More failed, until the next try.
    private(set) var allowProblem: String?

    /// The refreshes and measures under way, which can overlap when the account changes during one.
    private var refreshing = 0
    private var measuring = 0
    private var measuringCopy = 0

    /// Counts the times an export was written down, so a view that read ``lastExport`` draws again.
    private var exportsRecorded = 0

    @ObservationIgnored private let control: any AccountControl
    @ObservationIgnored private let instanceID: @MainActor () -> String?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private var exporting: Task<Void, Never>?
    @ObservationIgnored private var automatic: Task<Void, Never>?

    /// The longest wait before an export on its own that failed is tried again.
    static let retryAfter: TimeInterval = 15 * 60

    /// The keys the export schedule is kept under.
    ///
    /// The interval and the folder are kept once for the app. The times are kept for each Marfa, by its instance ID.
    enum Key {
        static let interval = "settings.account.exportInterval"
        static let folder = "settings.account.exportFolder"

        static func lastExport(of instance: String) -> String { "settings.account.lastExport.\(instance)" }
        static func lastAttempt(of instance: String) -> String { "settings.account.lastExportAttempt.\(instance)" }
    }

    /// - Parameter instanceID: The instance ID of the Marfa open now, or `nil` while none is.
    public init(
        control: any AccountControl, instanceID: @escaping @MainActor () -> String?,
        defaults: UserDefaults, now: @escaping @MainActor () -> Date = { .now }
    ) {
        self.control = control
        self.instanceID = instanceID
        self.defaults = defaults
        self.now = now
        interval = defaults.string(forKey: Key.interval).flatMap(ExportInterval.init(rawValue:)) ?? .never
        refreshFolder()
    }

    /// The Marfa signed in to, or `nil` while none is open.
    public var account: AccountState? { control.account }

    /// Whether the Marfa can be reached, so an export or a download can run.
    var canReachMarfa: Bool { account?.reach == .reachable }

    /// Why an export or a download can't run now, or `nil` when it can.
    var marfaUnavailable: String? {
        switch account?.reach {
        case .reachable: nil
        case .signInRefused: Words.whenSignInAccepted.string
        default: Words.whenReachable.string
        }
    }

    // MARK: Files

    /// Asks the Marfa what only it knows, then measures the files.
    func refresh() async {
        refreshFolder()
        refreshing += 1
        await control.refresh()
        refreshing -= 1
        async let files: Void = measure()
        async let store: Void = measureCopy()
        _ = await (files, store)
    }

    /// Acts on a change of the account: asks the Marfa again once it can be reached, and measures again once a fill
    /// ends, because the copy can't measure its attachments while it fills.
    func accountChanged(from old: AccountState?, to new: AccountState?) async {
        if new?.reach == .reachable, old?.reach != .reachable {
            await refresh()
        } else if old?.isFilling == true, new?.isFilling == false {
            async let files: Void = measure()
            async let store: Void = measureCopy()
            _ = await (files, store)
        }
    }

    /// Measures the files kept on this Mac.
    func measure() async {
        guard account != nil else {
            sizes = .unmeasured
            return
        }
        measuring += 1
        defer { measuring -= 1 }
        do {
            sizes = try await control.measureFiles()
            filesProblem = nil
        } catch {
            sizes = .unmeasured
            filesProblem = error.reason
        }
    }

    /// Measures the copy's store, and leaves no size when it can't be read.
    func measureCopy() async {
        guard account != nil else {
            copySize = nil
            return
        }
        measuringCopy += 1
        defer { measuringCopy -= 1 }
        do {
            copySize = try await control.measureCopy()
        } catch {
            copySize = nil
        }
    }

    /// Clears the opened files at once while the Marfa can be reached, and asks first while it can't.
    func clear() async {
        guard account != nil, !isClearing else { return }
        if canReachMarfa {
            await clearNow()
        } else {
            confirmingClear = true
        }
    }

    /// Clears the opened files, then measures again.
    ///
    /// Attachments, files waiting to be sent and files part fetched stay: the data layer removes only what the Marfa
    /// can send again.
    func clearNow() async {
        confirmingClear = false
        guard account != nil, !isClearing else { return }
        isClearing = true
        defer { isClearing = false }
        do {
            _ = try await control.clearOpenedFiles()
        } catch {
            await measure()
            await measureCopy()
            filesProblem = error.reason
            return
        }
        await measure()
        await measureCopy()
    }

    // MARK: Download again

    /// Whether everything can be downloaded again now: a fill the copy started is as good as another.
    var canDownloadAgain: Bool {
        guard let account, canReachMarfa else { return false }
        return account.download != .running && !account.isFilling && !account.isAllowingMore && !account.isSigningOut
    }

    /// Starts downloading everything the copy holds again, which goes on when the settings close.
    func downloadAgain() {
        guard canDownloadAgain else { return }
        control.downloadAgain()
    }

    func cancelDownload() async {
        await control.cancelDownload()
    }

    // MARK: Export

    /// Exports everything to `destination`, which the person chose.
    ///
    /// While an automatic export runs, this one waits for it and then starts. While the Marfa can't be reached it
    /// fails at once and says why.
    func startExport(to destination: URL) {
        guard export != .running, export != .waiting else { return }
        if let reason = marfaUnavailable {
            export = .failed(reason)
            return
        }
        let automatic = automatic
        export = automatic == nil ? .running : .waiting
        exporting = Task { [control] in
            if let automatic {
                await automatic.value
                // Cancel already set the row back, and a new export may have started since.
                if Task.isCancelled { return }
                export = .running
            }
            do throws(AccountFailure) {
                try await control.exportEverything(to: destination)
                export = .finished(destination)
            } catch {
                export = Task.isCancelled ? .idle : .failed(error.reason)
            }
            exporting = nil
            await measureCopy()
        }
    }

    /// Stops the export the person asked for, or stops it waiting.
    ///
    /// The archive arrives in a temporary file, so nothing is left at the destination.
    func cancelExport() {
        exporting?.cancel()
        if export == .waiting { export = .idle }
    }

    /// Stops the automatic export under way.
    ///
    /// The last export in the folder stays.
    func cancelAutomaticExport() {
        automatic?.cancel()
    }

    /// Waits for the export under way, if any.
    func finishExport() async {
        await exporting?.value
    }

    /// A name for a new export, such as `mira.marfa.so 2026-12-07.tar`.
    func suggestedName() -> String {
        let day = now().formatted(.iso8601.year().month().day())
        return "\(account?.host ?? "Marfa") \(day).tar"
    }

    // MARK: Export automatically

    /// Sets how often to export on its own.
    ///
    /// Choosing a time when none was set asks for the folder at once, through `chooseFolder`. When the person cancels,
    /// the choice goes back to Never.
    public func choose(_ interval: ExportInterval, chooseFolder: @MainActor () async -> URL?) async {
        guard interval != .never else {
            set(.never)
            return
        }
        if self.interval == .never || folder == nil {
            guard let chosen = await chooseFolder(), let bookmark = Self.bookmark(for: chosen) else {
                set(.never)
                return
            }
            defaults.set(bookmark, forKey: Key.folder)
            folder = chosen
        }
        set(interval)
    }

    private func set(_ interval: ExportInterval) {
        self.interval = interval
        defaults.set(interval.rawValue, forKey: Key.interval)
        scheduleProblem = nil
        if let instance = instanceID() { defaults.removeObject(forKey: Key.lastAttempt(of: instance)) }
    }

    /// Whether a time is chosen but its folder can't be found, so no export runs until it can.
    var folderMissing: Bool { interval != .never && folder == nil }

    /// The time of the last export the open Marfa made on its own, if any.
    var lastExport: Date? {
        _ = exportsRecorded
        return instanceID().flatMap { defaults.object(forKey: Key.lastExport(of: $0)) as? Date }
    }

    /// Whether an export on its own is due now for the open Marfa: its time has come and it can be reached.
    ///
    /// After a failure it waits the shorter of its own time and ``retryAfter`` before it tries again. Another Marfa's
    /// export or failed attempt changes nothing here.
    var isExportDue: Bool {
        guard let seconds = interval.seconds, folder != nil, canReachMarfa, !isExportingAutomatically,
            export != .running, let instance = instanceID()
        else { return false }
        if let attempt = defaults.object(forKey: Key.lastAttempt(of: instance)) as? Date,
            now().timeIntervalSince(attempt) < min(seconds, Self.retryAfter)
        {
            return false
        }
        guard let last = lastExport else { return true }
        return now().timeIntervalSince(last) >= seconds
    }

    /// Exports to the chosen folder when an export is due, replacing the last one there once the new one is whole.
    ///
    /// It looks for the folder again first, so a folder that comes back is used again. It shows in the Export
    /// automatically row, and leaves the export the person asked for as it was.
    func exportIfDue() async {
        refreshFolder()
        guard isExportDue, let folder, let host = account?.host, let instance = instanceID() else { return }
        isExportingAutomatically = true
        let task = Task { [control] in
            let scoped = folder.startAccessingSecurityScopedResource()
            defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
            do throws(AccountFailure) {
                try await control.exportEverything(to: folder.appending(path: "\(host).tar"))
                defaults.set(now(), forKey: Key.lastExport(of: instance))
                defaults.removeObject(forKey: Key.lastAttempt(of: instance))
                exportsRecorded += 1
                scheduleProblem = nil
            } catch {
                defaults.set(now(), forKey: Key.lastAttempt(of: instance))
                if !Task.isCancelled { scheduleProblem = error.reason }
            }
            isExportingAutomatically = false
            automatic = nil
            await measureCopy()
        }
        automatic = task
        await task.value
    }

    /// Checks once a minute whether an export is due, for as long as the task runs.
    public func runSchedule() async {
        while !Task.isCancelled {
            await exportIfDue()
            try? await Task.sleep(for: .seconds(60))
        }
    }

    /// A bookmark that keeps the folder across launches, with the security scope a sandboxed build needs.
    static func bookmark(for folder: URL) -> Data? {
        (try? folder.bookmarkData(options: .withSecurityScope)) ?? (try? folder.bookmarkData())
    }

    static func resolve(_ bookmark: Data) -> URL? {
        var stale = false
        return resolve(bookmark, isStale: &stale)
    }

    private static func resolve(_ bookmark: Data, isStale stale: inout Bool) -> URL? {
        (try? URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, bookmarkDataIsStale: &stale))
            ?? (try? URL(resolvingBookmarkData: bookmark, options: [], bookmarkDataIsStale: &stale))
    }

    /// Finds the chosen folder from its bookmark, and keeps a fresh bookmark when the folder moved.
    ///
    /// The chosen time stays either way: a folder that can't be found shows as a problem until it can. A fresh
    /// bookmark replaces the old one only when it keeps the security scope, so a sandboxed build can still reach the
    /// folder after the next launch.
    private func refreshFolder() {
        var stale = false
        let found = defaults.data(forKey: Key.folder).flatMap { Self.resolve($0, isStale: &stale) }
        if found != folder { folder = found }
        if stale, let found, let renewed = Self.renewedBookmark(for: found) {
            defaults.set(renewed, forKey: Key.folder)
        }
    }

    /// A security-scoped bookmark for a folder resolved from a stale one, made while the folder is reachable.
    static func renewedBookmark(for folder: URL) -> Data? {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        return try? folder.bookmarkData(options: .withSecurityScope)
    }

    // MARK: Sign-in

    /// Signs in again so the owner can allow what this sign-in left out.
    ///
    /// The copy stays open.
    func allowMore(using session: WebAuthenticationSession) async {
        guard !isAllowing else { return }
        isAllowing = true
        defer { isAllowing = false }
        do throws(AccountFailure) {
            try await control.allowMore(using: session)
            allowProblem = nil
            await control.refresh()
        } catch {
            allowProblem = error.reason
        }
    }

    /// Signs out as the app's Sign Out does, asking first about changes waiting to send.
    public func signOut() async {
        await control.signOut()
    }
}
