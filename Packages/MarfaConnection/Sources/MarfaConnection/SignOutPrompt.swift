import BrowserCore
import Foundation
import Observation

/// The question a sign-out waits on, the person's answer to it, and what to tell the person when it ends.
///
/// Each window that can show the question says when it appears, becomes active and closes. One window holds the
/// question: the one active last when it was asked. Only that window shows it, and only closing that window answers
/// it, as Cancel does. With no window open, the question is asked in an alert of its own. Whenever a sign-out ends
/// without signing out for a reason the person did not choose, ``notice`` says so, titled Not Signed Out, in the window
/// active last, or an alert of its own says so when no window is open, so a sign-out never stops without a word. A
/// sign-out that signs out says what the person still needs to know, titled Signed Out: how many changes stay on this
/// Mac, which discarded new items stay on the Marfa, and that the Marfa did not confirm ending the sign-in.
@MainActor
@Observable
public final class SignOutPrompt {
    /// What a notice says: a title for the alert and the message under it.
    public struct Notice: Equatable, Sendable {
        public var title: String
        public var message: String

        public init(title: String, message: String) {
            self.title = title
            self.message = message
        }

        /// A notice that the sign-out did not happen.
        static func stayed(_ message: String) -> Notice {
            Notice(title: Words.signOutNoticeTitle.string, message: message)
        }
    }

    /// How the prompt asks and tells when no window is open to do it in.
    public struct Standalone: Sendable {
        /// Asks the question in an alert of its own and returns the person's answer.
        public var ask: @MainActor (SignOutQuestion) async -> UnsentChoice
        /// Shows a notice in an alert of its own.
        public var tell: @MainActor (Notice) -> Void
        /// Ends the alert ``ask`` shows without the person's answer, so it returns Stay Signed In. Does nothing when no
        /// such alert is on screen.
        public var end: @MainActor () -> Void

        public init(
            ask: @escaping @MainActor (SignOutQuestion) async -> UnsentChoice,
            tell: @escaping @MainActor (Notice) -> Void,
            end: @escaping @MainActor () -> Void = {}
        ) {
            self.ask = ask
            self.tell = tell
            self.end = end
        }
    }

    /// The question waiting for an answer in a window, or `nil` when none is.
    public private(set) var question: SignOutQuestion?
    /// Why the person is still signed in, or which discarded new items stay on their Marfa, with the title to show
    /// it under, for the window that ``holder`` names to show, or `nil` when there is nothing to tell.
    public private(set) var notice: Notice?
    /// Counts the questions asked, so a dismissal meant for one question never answers a later one.
    public private(set) var round = 0
    /// The window that shows ``question`` and ``notice``: the one that held the question or notice when it appeared,
    /// otherwise the window active last. `nil` when no window is open.
    public var holder: UUID? { pinned ?? windows.last }

    @ObservationIgnored private let standalone: Standalone
    @ObservationIgnored private var answering: CheckedContinuation<UnsentChoice, Never>?
    /// Whether ``answering`` waits on an alert of its own rather than a window.
    @ObservationIgnored private var inStandalone = false
    /// The open windows that can show the question, in the order the person used them.
    public let windows = WindowOrder()
    /// The window holding the open question or notice.
    private var pinned: UUID?

    /// - Parameter standalone: How to ask and tell when no window is open.
    public init(standalone: Standalone) {
        self.standalone = standalone
    }

    /// Asks `question` and waits for the person's answer: in the window active last, or in an alert of its own when no
    /// window is open.
    ///
    /// A question still open is answered Stay Signed In first, and a notice still showing is cleared.
    public func ask(_ question: SignOutQuestion) async -> UnsentChoice {
        answer(.stay)
        notice = nil
        guard let window = windows.last else {
            pinned = nil
            round += 1
            let mine = round
            return await withCheckedContinuation { continuation in
                answering = continuation
                inStandalone = true
                let standalone = standalone
                // The person's answer comes back through ``answer(_:)``, as a window's does, so a quit can end it too.
                Task { @MainActor [weak self] in
                    let choice = await standalone.ask(question)
                    guard let self, round == mine, answering != nil else { return }
                    answer(choice)
                }
            }
        }
        round += 1
        return await withCheckedContinuation { continuation in
            answering = continuation
            pinned = window
            self.question = question
        }
    }

    /// Gives the person's choice to the sign-out waiting on ``question``.
    public func answer(_ choice: UnsentChoice) {
        guard let waiting = answering else { return }
        question = nil
        answering = nil
        if inStandalone {
            inStandalone = false
            standalone.end()
        }
        if notice == nil { pinned = nil }
        waiting.resume(returning: choice)
    }

    /// Answers Stay Signed In when `window` holds the question of `round` and it is still open; the person dismissed it.
    public func dismiss(round: Int, window: UUID) {
        guard round == self.round, question != nil, window == holder else { return }
        answer(.stay)
    }

    /// Tells the person why a sign-out that ended as `result` left them signed in, unless they chose to stay, or what
    /// a sign-out leaves behind: changes kept on this Mac, a discarded new item on their Marfa, or a sign-in the Marfa
    /// may still list.
    public func finished(_ result: SignOutResult) {
        switch result {
        case .stayedSignedIn(let reason):
            if let words = Self.words(for: reason) { tell(.stayed(words)) }
        case .signedOut(let kept, _, let reached, let endedAtMarfa):
            var lines: [String] = []
            if kept > 0 { lines.append(Words.signOutKept(kept)) }
            if !reached.isEmpty { lines.append(Words.signOutReached(reached.map(\.title))) }
            if !endedAtMarfa { lines.append(Words.signOutNotConfirmed.string) }
            if !lines.isEmpty {
                tell(Notice(title: Words.signOutSignedOutTitle.string, message: lines.joined(separator: "\n\n")))
            }
        }
    }

    /// Clears ``notice`` once the person has read it.
    public func dismissNotice() {
        notice = nil
        if question == nil { pinned = nil }
    }

    /// A window that can show the question closed, and ``windows`` has dropped it.
    ///
    /// When it held the open question, that answers Stay Signed In, as Cancel does, and the person is told. When it held
    /// a notice, the notice moves to the window active last, or to an alert of its own.
    public func windowClosed(_ id: UUID) {
        guard id == pinned else { return }
        pinned = nil
        if question != nil {
            answer(.stay)
            tell(.stayed(Words.signOutWindowClosed.string))
        } else if let notice {
            self.notice = nil
            tell(notice)
        }
    }

    /// Shows `notice` in the window active last, or in an alert of its own when no window is open.
    private func tell(_ notice: Notice) {
        guard let window = windows.last else {
            self.notice = nil
            standalone.tell(notice)
            return
        }
        if question == nil { pinned = window }
        self.notice = notice
    }

    /// What to tell the person about staying signed in for `reason`, or `nil` when they chose it.
    static func words(for reason: StayReason) -> String? {
        switch reason {
        case .chose:
            nil
        case .textNotKept:
            Words.signOutTextNotKept(reason.words ?? "")
        case .failed(let why):
            Words.signOutStillSignedIn(why)
        }
    }
}
