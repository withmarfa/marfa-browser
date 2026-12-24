import Foundation
import Synchronization
import os

/// The steps of a launch, as signposts that Instruments and `Scripts/measure-app.py` read by name.
///
/// Each step is marked once in the life of the app, so what a window opened later draws is not taken for the launch.
public enum LaunchSignposts {
    private static let signposter = OSSignposter(
        subsystem: Bundle.main.bundleIdentifier ?? "MarfaBrowser", category: "Launch")
    private static let marked = Mutex<Set<String>>([])

    private static func isFirst(_ step: String) -> Bool {
        marked.withLock { $0.insert(step).inserted }
    }

    /// Runs `body`, the open of a working copy, as the interval "Open copy".
    public static func openingCopy<Value: Sendable, Failure>(
        _ body: () async throws(Failure) -> Value
    ) async throws(Failure) -> Value {
        guard isFirst("open") else { return try await body() }
        let state = signposter.beginInterval("Open copy")
        defer { signposter.endInterval("Open copy", state) }
        return try await body()
    }

    /// Marks that Home asked the copy for its lists.
    public static func homeAsked() {
        if isFirst("asked") { signposter.emitEvent("Home asked") }
    }

    /// Marks that a list of Home knows its first items.
    public static func homeRead() {
        if isFirst("read") { signposter.emitEvent("Home read") }
    }

    /// Marks that a list of Home drew its first row.
    public static func homeDrawn() {
        if isFirst("drawn") { signposter.emitEvent("Home drawn") }
    }

    /// Marks that the copy holds all its Marfa had, so what the app does from now on is what it costs at rest.
    public static func caughtUp() {
        if isFirst("caught up") { signposter.emitEvent("Caught up") }
    }
}
