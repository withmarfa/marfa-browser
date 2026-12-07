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
public final class AccountModel {
    /// Where an export stands.
    public enum Transfer: Sendable, Hashable {
        case idle
        case running
        /// The archive is whole at this file.
        case finished(URL)
        /// It stopped, for this reason. Nothing was left at the destination.
        case failed(String)
    }

    /// The bytes of the files kept on this Mac, each `nil` until measured.
    public private(set) var sizes: FileSizes = .unmeasured
    /// Why the sizes or the last Clear failed, until the next try.
    public private(set) var filesProblem: String?
    public private(set) var isClearing = false
    /// Whether Clear waits for the person to confirm it, because the files can't be fetched again now.
    public var confirmingClear = false

    public private(set) var export: Transfer = .idle

    public private(set) var interval: ExportInterval
    /// The folder exports go to on their own, or `nil` when none was chosen.
    public private(set) var folder: URL?
    /// Why the last export on its own failed, until one succeeds.
    public private(set) var scheduleProblem: String?

    public private(set) var isAllowing = false
    /// Why the last Allow More failed, until the next try.
    public private(set) var allowProblem: String?

    @ObservationIgnored private let control: any AccountControl
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private var exporting: Task<Void, Never>?

    /// The longest wait before an export on its own that failed is tried again.
    static let retryAfter: TimeInterval = 15 * 60

    private enum Key {
        static let interval = "settings.account.exportInterval"
        static let folder = "settings.account.exportFolder"
        static let lastExport = "settings.account.lastExport"
        static let lastAttempt = "settings.account.lastExportAttempt"
    }

    public init(
        control: any AccountControl, defaults: UserDefaults = .standard, now: @escaping @MainActor () -> Date = { .now }
    ) {
        self.control = control
        self.defaults = defaults
        self.now = now
        interval = defaults.string(forKey: Key.interval).flatMap(ExportInterval.init(rawValue:)) ?? .never
        folder = defaults.data(forKey: Key.folder).flatMap(Self.resolve)
        if folder == nil { interval = .never }
    }

    /// The Marfa signed in to, or `nil` while none is open.
    public var account: AccountState? { control.account }

    /// Whether the Marfa can be reached, so an export can run.
    public var canReachMarfa: Bool { account?.reach == .reachable }

    // MARK: Files

    /// Asks the Marfa what only it knows, then measures the files.
    public func refresh() async {
        await control.refresh()
        await measure()
    }

    /// Measures the files kept on this Mac.
    public func measure() async {
        guard account != nil else {
            sizes = .unmeasured
            return
        }
        do {
            sizes = try await control.measureFiles()
            filesProblem = nil
        } catch {
            sizes = .unmeasured
            filesProblem = error.reason
        }
    }

    /// Clears the opened files at once while the Marfa can be reached, and asks first while it can't.
    public func clear() async {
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
    public func clearNow() async {
        confirmingClear = false
        guard account != nil, !isClearing else { return }
        isClearing = true
        defer { isClearing = false }
        do {
            _ = try await control.clearOpenedFiles()
        } catch {
            await measure()
            filesProblem = error.reason
            return
        }
        await measure()
    }

    // MARK: Export

    /// Exports everything to `destination`, which the person chose.
    public func startExport(to destination: URL) {
        guard canReachMarfa, export != .running else { return }
        export = .running
        exporting = Task { [control] in
            do throws(AccountFailure) {
                try await control.exportEverything(to: destination)
                export = .finished(destination)
            } catch {
                export = Task.isCancelled ? .idle : .failed(error.reason)
            }
            exporting = nil
        }
    }

    /// Stops the export.
    ///
    /// The archive arrives in a temporary file, so nothing is left at the destination.
    public func cancelExport() {
        exporting?.cancel()
    }

    /// Waits for the export under way, if any.
    func finishExport() async {
        await exporting?.value
    }

    /// A name for a new export, such as `mira.marfa.so 2026-12-07.tar`.
    public func suggestedName() -> String {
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
        defaults.removeObject(forKey: Key.lastAttempt)
    }

    /// The time of the last export made on its own, if any.
    public var lastExport: Date? { defaults.object(forKey: Key.lastExport) as? Date }

    /// Whether an export on its own is due now: its time has come and the Marfa can be reached.
    ///
    /// After a failure it waits the shorter of its own time and ``retryAfter`` before it tries again.
    var isExportDue: Bool {
        guard let seconds = interval.seconds, folder != nil, canReachMarfa, export != .running else { return false }
        if let attempt = defaults.object(forKey: Key.lastAttempt) as? Date,
            now().timeIntervalSince(attempt) < min(seconds, Self.retryAfter)
        {
            return false
        }
        guard let last = lastExport else { return true }
        return now().timeIntervalSince(last) >= seconds
    }

    /// Exports to the chosen folder when an export is due, replacing the last one there once the new one is whole.
    ///
    /// It shows in the Export row as any export does, and Cancel stops it.
    public func exportIfDue() async {
        guard isExportDue, let folder, let host = account?.host else { return }
        export = .running
        let task = Task { [control] in
            let scoped = folder.startAccessingSecurityScopedResource()
            defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
            do throws(AccountFailure) {
                try await control.exportEverything(to: folder.appending(path: "\(host).tar"))
                defaults.set(now(), forKey: Key.lastExport)
                defaults.removeObject(forKey: Key.lastAttempt)
                scheduleProblem = nil
            } catch {
                defaults.set(now(), forKey: Key.lastAttempt)
                if !Task.isCancelled { scheduleProblem = error.reason }
            }
            export = .idle
            exporting = nil
        }
        exporting = task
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
        return (try? URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, bookmarkDataIsStale: &stale))
            ?? (try? URL(resolvingBookmarkData: bookmark, options: [], bookmarkDataIsStale: &stale))
    }

    // MARK: Sign-in

    /// Signs in again so the owner can allow what this sign-in left out.
    ///
    /// The copy stays open.
    public func allowMore(using session: WebAuthenticationSession) async {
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
