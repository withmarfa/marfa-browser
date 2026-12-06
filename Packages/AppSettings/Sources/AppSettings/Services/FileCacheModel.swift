import BrowserCore
import Foundation
import Observation

/// What the settings window needs of the open Marfa's cache of files.
///
/// The data layer answers it. A Marfa that is not open has no cache, so the window says so and changes nothing.
@MainActor
public protocol FileCacheControl: AnyObject {
    /// Whether a Marfa is open, so there is a cache to read and change.
    var isAvailable: Bool { get }
    /// The bytes of fetched files the cache holds.
    func heldBytes() async throws -> UInt64
    /// Makes `limit` the cache's budget and trims the cache to it now.
    func apply(_ limit: FileCacheLimit) async throws
    /// Removes the fetched files the Marfa can send again, and keeps the files attached to items.
    func clearFetchedFiles() async throws
}

/// The opened-files row of General: the size held, a limit and Clear.
@MainActor
@Observable
public final class FileCacheModel {
    /// The bytes held, or `nil` while unknown or when no Marfa is open.
    public private(set) var heldBytes: UInt64?
    public private(set) var isBusy = false
    /// Why the last change or read failed, until the next one.
    public private(set) var problem: String?

    @ObservationIgnored private let control: any FileCacheControl

    public init(control: any FileCacheControl) {
        self.control = control
    }

    /// Whether a Marfa is open, so Clear and the limit act on something.
    public var isAvailable: Bool { control.isAvailable }

    /// The size held as the Mac writes it, such as `1.2 GB`.
    public var heldText: String? {
        heldBytes.map { ByteCountFormatter.string(fromByteCount: Int64(clamping: $0), countStyle: .file) }
    }

    /// Reads the size held now.
    public func refresh() async {
        guard control.isAvailable else {
            heldBytes = nil
            return
        }
        problem = await readHeld() ? nil : Words.cacheReadFailed
    }

    /// Passes a new limit to the cache, which trims to it at once.
    ///
    /// With no Marfa open the limit is kept in the preferences, and the data layer applies it when a Marfa opens.
    public func apply(_ limit: FileCacheLimit) async {
        guard control.isAvailable else { return }
        await change { try await $0.apply(limit) }
    }

    /// Removes the fetched files, then reads the size again.
    public func clear() async {
        guard control.isAvailable, !isBusy else { return }
        await change { try await $0.clearFetchedFiles() }
    }

    /// Makes one change, then reads the size again without hiding a failure of the change.
    private func change(_ change: @MainActor (any FileCacheControl) async throws -> Void) async {
        isBusy = true
        defer { isBusy = false }
        var failed = false
        do {
            try await change(control)
        } catch {
            failed = true
        }
        let read = await readHeld()
        problem = failed ? Words.cacheChangeFailed : (read ? nil : Words.cacheReadFailed)
    }

    private func readHeld() async -> Bool {
        do {
            heldBytes = try await control.heldBytes()
            return true
        } catch {
            heldBytes = nil
            return false
        }
    }
}
