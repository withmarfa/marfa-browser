import Foundation
import Observation

/// The question a sign-out waits on, for the app's windows to show, and the person's answer to it.
///
/// Each window that can show the question says when it appears and when it closes. A window that closes while the
/// question is open answers Stay Signed In, as Cancel does, and with no window open the question is answered Stay
/// Signed In at once, so a sign-out never waits for an answer no one can give.
@MainActor
@Observable
public final class SignOutPrompt {
    /// The question waiting for an answer, or `nil` when none is.
    public private(set) var question: SignOutQuestion?
    /// Counts the questions asked, so a dismissal meant for one question never answers a later one.
    public private(set) var round = 0

    @ObservationIgnored private var answering: CheckedContinuation<UnsentChoice, Never>?
    @ObservationIgnored private var windows = 0

    public struct Standalone: Sendable {
        public var ask: @MainActor (SignOutQuestion) async -> UnsentChoice
        public var tell: @MainActor (String) -> Void
        public init(
            ask: @escaping @MainActor (SignOutQuestion) async -> UnsentChoice,
            tell: @escaping @MainActor (String) -> Void
        ) {
            self.ask = ask
            self.tell = tell
        }
    }
    public private(set) var holder: UUID?
    public private(set) var notice: String?

    public init(standalone: Standalone = Standalone(ask: { _ in .stay }, tell: { _ in })) {}
    public func windowActivated(_ id: UUID) {}
    public func dismissNotice() {}

    /// Shows `question` and waits for the person's answer.
    ///
    /// A question still open is answered Stay Signed In first.
    public func ask(_ question: SignOutQuestion) async -> UnsentChoice {
        answer(.stay)
        guard windows > 0 else { return .stay }
        round += 1
        return await withCheckedContinuation { continuation in
            answering = continuation
            self.question = question
        }
    }

    /// Gives the person's choice to the sign-out waiting on ``question``.
    public func answer(_ choice: UnsentChoice) {
        question = nil
        let waiting = answering
        answering = nil
        waiting?.resume(returning: choice)
    }

    /// Answers Stay Signed In, when the question of `round` is the one still open; the person dismissed it.
    public func dismiss(round: Int, window: UUID) {
        guard round == self.round, question != nil else { return }
        answer(.stay)
    }

    /// A window that shows the question appeared.
    public func windowAppeared(_ id: UUID) {
        windows += 1
    }

    /// A window that shows the question closed, which answers an open question as Cancel does.
    public func windowClosed(_ id: UUID) {
        windows = max(0, windows - 1)
        if question != nil { answer(.stay) }
    }
}
