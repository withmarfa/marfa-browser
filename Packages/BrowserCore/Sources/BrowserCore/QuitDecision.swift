import Foundation

/// Decides a quit, in the order that keeps the person's text.
///
/// A quit asks first about work under way on this Mac's programs, then stops a running sign-out and asks every text
/// field to save while it waits for the work under way in the windows
/// (``UnsavedText/registerWork(_:outOfTime:finish:)``), then, when a field could not keep its text or work did not
/// finish, asks whether to quit anyway. Once the quit goes ahead it stops that work and returns only after it has
/// ended. Don't Quit at either question ends the quit with the work still running and nothing acknowledged; Quit Anyway
/// acknowledges what the question listed (``UnsavedText/wentAhead()``).
///
/// It cannot be made without everything it needs, so no quit is ever decided without the text fields. It names no
/// feature package's types: the app passes the sign-outs and the programs in as closures.
@MainActor
public final class QuitDecision {
    /// The work under way on this Mac's programs, such as installing Marfa, which a quit asks about and stops.
    public struct Work {
        /// Whether work is under way that a quit asks about before it goes on.
        public var isUnderWay: @MainActor () -> Bool
        /// Asks whether to stop that work and quit.
        ///
        /// It answers `true` to quit, and is asked only while work is under way.
        public var askToStop: @MainActor () async -> Bool
        /// Stops the work, and returns once it and every program it started have ended.
        public var stop: @MainActor () async -> Void

        public init(
            isUnderWay: @escaping @MainActor () -> Bool, askToStop: @escaping @MainActor () async -> Bool,
            stop: @escaping @MainActor () async -> Void
        ) {
            self.isUnderWay = isUnderWay
            self.askToStop = askToStop
            self.stop = stop
        }
    }

    /// What to tell AppKit when it asks about a quit the app did not start, such as a `terminate(_:)` call that did not
    /// go through the app's own quit.
    public enum UnstartedQuit: Equatable, Sendable {
        /// Quit at once: nothing is pending, or the app has already decided to quit.
        case now
        /// Do not quit: a quit is deciding, and a second one could stop it.
        case cancel
        /// Ask first: call ``decide()`` and reply with its answer.
        case later
    }

    private let text: UnsavedText
    private let flush: @MainActor () async -> FlushReport
    private let signOutIsRunning: @MainActor () -> Bool
    private let work: Work
    private let askQuitAnyway: @MainActor (FlushReport) async -> Bool

    /// Whether a quit is being decided, from its first question until its answer.
    public private(set) var isDeciding = false
    /// Whether the app chose to quit and is quitting, so AppKit's own ask quits at once.
    public private(set) var isDecided = false

    /// - Parameters:
    ///   - text: The app's text fields.
    ///   - flush: Stops a running sign-out, then asks every text field in `text` to save, within its time limit.
    ///   - signOutIsRunning: Whether a sign-out is running, which makes a quit the app did not start ask first.
    ///   - work: The work on this Mac's programs.
    ///   - askQuitAnyway: Shows the person which text could not be kept and which work did not finish, and answers
    ///     `true` for Quit Anyway.
    public init(
        text: UnsavedText, flush: @escaping @MainActor () async -> FlushReport,
        signOutIsRunning: @escaping @MainActor () -> Bool, work: Work,
        askQuitAnyway: @escaping @MainActor (FlushReport) async -> Bool
    ) {
        self.text = text
        self.flush = flush
        self.signOutIsRunning = signOutIsRunning
        self.work = work
        self.askQuitAnyway = askQuitAnyway
    }

    /// Starts the app's own quit, such as the Quit command or a quit Apple Event, and says whether it started.
    ///
    /// It sets ``UnsavedText/quitting``, so no window asks its own question on the way out. A quit asked for while one
    /// is under way starts nothing, and `answer` hears the first quit's answer.
    ///
    /// - Parameter answer: Told once whether the app quits: no when the quit stops, yes from ``ended()``.
    @discardableResult
    public func start(answer: (@MainActor (Bool) -> Void)? = nil) -> Bool {
        text.quitStarted(answer: answer)
    }

    /// Decides the quit, and answers whether the app quits.
    ///
    /// It asks about the work on this Mac's programs, saves the text while it waits for the work in the windows, asks
    /// whether to quit anyway when some text could not be kept or some work did not finish, and once the quit goes
    /// ahead stops the programs' work.
    ///
    /// A quit that stops tells every field and every asker (``UnsavedText/quitStopped()``). A call while a quit is
    /// deciding answers `false` and changes nothing, so it never stops the quit under way.
    public func decide() async -> Bool {
        guard !isDeciding else { return false }
        isDeciding = true
        defer { isDeciding = false }
        if work.isUnderWay(), !(await work.askToStop()) {
            text.quitStopped()
            return false
        }
        async let unfinished = text.finishWork()
        var report = await flush()
        report.unfinished = await unfinished
        if !report.canProceed {
            guard await askQuitAnyway(report) else {
                text.quitStopped()
                return false
            }
            text.wentAhead()
        }
        await work.stop()
        isDecided = true
        return true
    }

    /// Decides what AppKit does with a quit the app did not start, and starts the quit when it asks first.
    public func unstartedQuit() -> UnstartedQuit {
        if isDeciding { return .cancel }
        if isDecided { return .now }
        guard text.count > 0 || text.hasWork || signOutIsRunning() || work.isUnderWay() else { return .now }
        guard text.quitStarted() else { return .cancel }
        return .later
    }

    /// The app chose to quit but `terminate(_:)` returned, because something such as a sheet refused the quit: the
    /// quit stops, and the next one asks again.
    public func terminateReturned() {
        isDecided = false
        text.quitStopped()
    }

    /// The app is terminating, so everything that asked to quit hears that it quits.
    public func ended() {
        text.quitEnded()
    }
}
