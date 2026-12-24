import Foundation
import Synchronization
import os

/// The steps of a launch, as signposts Instruments and `Scripts/launch-time.sh` read by name.
///
/// Each step is marked once in the life of the app: the first copy opened, the first read of Home's lists and the first
/// list drawn.
public enum LaunchSignposts {
    /// The category the signposts are written in, which the script names.
    static let category = "Launch"
    private static let signposter = OSSignposter(
        subsystem: Bundle.main.bundleIdentifier ?? "MarfaBrowser", category: category)
    private static let marked = Mutex<Set<String>>([])

    private static func first(_ step: String) -> Bool {
        marked.withLock { $0.insert(step).inserted }
    }

    /// Runs `body`, the open of a working copy, as the interval "Open copy".
    public static func openingCopy<Value: Sendable, Failure>(
        _ body: () async throws(Failure) -> Value
    ) async throws(Failure) -> Value {
        guard first("open") else { return try await body() }
        let state = signposter.beginInterval("Open copy")
        defer { signposter.endInterval("Open copy", state) }
        return try await body()
    }

    /// Marks that Home asked the copy for its lists.
    public static func homeAsked() {
        if first("asked") { signposter.emitEvent("Home asked") }
    }

    /// Marks that the first of Home's lists has rows to show.
    public static func homeRead() {
        if first("read") { signposter.emitEvent("Home read") }
    }

    /// Marks that the first row of a list of Home was drawn.
    public static func homeDrawn() {
        if first("drawn") { signposter.emitEvent("Home drawn") }
    }
}
