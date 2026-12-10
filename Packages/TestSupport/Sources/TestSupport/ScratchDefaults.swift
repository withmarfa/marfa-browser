import Foundation
import Testing

/// A settings store of its own for one test, removed with its file when the last reference to it goes.
///
/// It is the store itself, not a holder of one, so it stays whole while anything the test made still reads it, and a
/// test that lets go of its variable early does not lose it. The store goes when the test's own values do.
///
/// The store's file is in a folder of its own in the temporary folder, not in the user's preferences folder: the
/// settings daemon writes a removed store's empty file back there after the test has deleted it, so a store named
/// there is never gone for good.
public final class ScratchDefaults: UserDefaults {
    /// The store's domain: the path of its file, without the `.plist` the system adds.
    public let suite: String
    private let folder: URL

    private init?(folder: URL, name: String) {
        self.folder = folder
        suite = folder.appending(path: name).path(percentEncoded: false)
        super.init(suiteName: suite)
    }

    /// A new store named for `prefix`.
    ///
    /// It never falls back to the test runner's own settings: when the system gives no store, the test fails.
    public static func make(_ prefix: String = "scratch") throws -> ScratchDefaults {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ScratchDefaults \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try #require(ScratchDefaults(folder: folder, name: prefix), "The system gave no settings store.")
    }

    deinit {
        removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }
}
