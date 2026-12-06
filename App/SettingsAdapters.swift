import AppSettings
import BrowserCore
import Marfa
import MarfaConnection
import Updates

/// Answers the settings window's file-cache row from the open Marfa's copy.
@MainActor
final class AppFileCache: FileCacheControl {
    private unowned let root: AppRoot

    init(root: AppRoot) {
        self.root = root
    }

    private var copy: WorkingCopy? {
        guard case .open(_, let copy) = root.connection?.state else { return nil }
        return copy
    }

    var isAvailable: Bool { copy != nil }

    func heldBytes() async throws -> UInt64 {
        try await copy?.blobs.cache().held ?? 0
    }

    func clearFetchedFiles() async throws {
        _ = try await copy?.blobs.removeFetchedFiles()
    }
}

/// The updater is what the settings window's update controls drive.
extension AppUpdater: @retroactive UpdateControl {}
