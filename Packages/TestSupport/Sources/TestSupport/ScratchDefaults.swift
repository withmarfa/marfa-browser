import Foundation
import Synchronization
import Testing

/// A settings store of its own for one test, removed with its file when the last reference to it goes.
///
/// It is the store itself, not a holder of one, so it stays whole while anything the test made still reads it, and a
/// test that lets go of its variable early does not lose it. The store goes when the test's own values do. A test that
/// needs a store that does more, such as one that counts writes, subclasses it.
///
/// The store's file is in a folder of its own in the temporary folder, not in the user's preferences folder: the
/// settings daemon writes a removed store's empty file back there after the test has deleted it, so a store named
/// there is never gone for good.
///
/// A test whose models keep the store alive past the test, in a reference cycle, leaves it for the end of the run: the
/// run removes every folder still left as it exits.
open class ScratchDefaults: UserDefaults {
    /// The store's domain: the path of its file, without the `.plist` the system adds.
    public let suite: String
    private let folder: URL

    private static let living = Mutex<Set<String>>([])
    private static let removesLeftoversAtExit: Void = {
        atexit {
            for path in ScratchDefaults.living.withLock({ $0 }) {
                try? FileManager.default.removeItem(atPath: path)
            }
        }
    }()

    /// A store named for `prefix`.
    ///
    /// It is `nil` when the system gives none. A test uses `make(_:)`.
    public required init?(prefix: String) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ScratchDefaults \(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        _ = Self.removesLeftoversAtExit
        Self.living.withLock { _ = $0.insert(folder.path(percentEncoded: false)) }
        self.folder = folder
        suite = folder.appending(path: prefix).path(percentEncoded: false)
        super.init(suiteName: suite)
    }

    /// A new store named for `prefix`.
    ///
    /// It never falls back to the test runner's own settings: when the system gives no store, the test fails.
    public static func make(_ prefix: String = "scratch") throws -> Self {
        try #require(Self(prefix: prefix), "The system gave no settings store.")
    }

    deinit {
        removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
        Self.living.withLock { _ = $0.remove(folder.path(percentEncoded: false)) }
    }
}
