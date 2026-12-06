import BrowserCore
import Foundation
import Marfa

/// One write the copy holds that the Marfa has not taken.
public struct HeldWrite: Sendable, Hashable, Identifiable {
    /// Where a write stands.
    public enum Standing: Sendable, Hashable {
        /// The Marfa has not answered it, and it goes with the next send.
        case waiting
        /// The Marfa did not accept the sign-in, so it goes once the person signs in again.
        case waitingForSignIn
        /// The Marfa refused it, so it will not be sent.
        case refused
        /// It is set aside, and will not be sent unless something outside the queue changes.
        case held

        /// Whether the write will still be sent without the person changing it.
        public var willSend: Bool {
            switch self {
            case .waiting, .waitingForSignIn: true
            case .refused, .held: false
            }
        }
    }

    public let id: String
    public let itemID: String?
    public let kind: WriteKind
    public let standing: Standing

    init(_ write: QueuedWrite) {
        id = write.id
        itemID = write.itemId
        kind = write.kind
        standing =
            switch write.verdict {
            case nil: .waiting
            case .blocked(.credentialRefused, _)?: .waitingForSignIn
            case .refused?: .refused
            default: .held
            }
    }

    /// Whether the Marfa has not taken `write`: no answer yet, or an answer that left it unsent.
    static func isUnsent(_ write: QueuedWrite) -> Bool {
        switch write.verdict {
        case nil, .refused?, .blocked?, .dead?: true
        case .accepted?, .merged?, .conflicted?: false
        }
    }
}

/// What to ask the person before signing out of a Marfa whose copy holds writes the Marfa has not taken.
///
/// It separates the writes that will still be sent from those that never will, offers only the choices that apply,
/// and says so in words for the person to read.
public struct SignOutQuestion: Sendable, Hashable {
    /// Every write the Marfa has not taken.
    public let writes: [HeldWrite]

    public init(writes: [HeldWrite]) {
        self.writes = writes
    }

    /// The writes that will still be sent: now, or once the person signs in again.
    public var willSend: [HeldWrite] { writes.filter(\.standing.willSend) }

    /// The writes that will never be sent as they are: refused or set aside.
    public var neverSends: [HeldWrite] { writes.filter { !$0.standing.willSend } }

    /// The choices that apply, in the order to show them.
    ///
    /// Sending is offered only for writes that a send can carry, and discarding only for writes that will never be sent.
    public var choices: [UnsentChoice] {
        var choices: [UnsentChoice] = []
        if writes.contains(where: { $0.standing == .waiting }) { choices.append(.sendFirst) }
        choices.append(.keepCopy)
        if !neverSends.isEmpty { choices.append(.discard) }
        choices.append(.stay)
        return choices
    }

    public var title: String { "Some changes have not been sent" }

    public var message: String {
        let waiting = writes.count { $0.standing == .waiting }
        let forSignIn = writes.count { $0.standing == .waitingForSignIn }
        let never = neverSends.count
        var sentences: [String] = []
        if waiting > 0 {
            sentences.append(
                "\(Self.changes(waiting).capitalizedFirst) \(Self.have(waiting)) not reached your Marfa yet.")
        }
        if forSignIn > 0 {
            sentences.append(
                "\(Self.changes(forSignIn).capitalizedFirst) will be sent once you sign in to your Marfa again.")
        }
        if never > 0 {
            let they = never == 1 ? "it" : "they"
            sentences.append("Your Marfa did not take \(Self.changes(never)), and \(they) will not be sent.")
        }
        if !willSend.isEmpty {
            sentences.append("Changes kept on this Mac are sent the next time you sign in to this Marfa.")
        }
        if never > 0 {
            sentences.append(
                "Discarding removes only the \(never == 1 ? "change" : "changes") that will not be sent.")
        }
        return sentences.joined(separator: " ")
    }

    private static func changes(_ count: Int) -> String {
        count == 1 ? "one change" : "\(count) changes"
    }

    private static func have(_ count: Int) -> String {
        count == 1 ? "has" : "have"
    }
}

extension String {
    fileprivate var capitalizedFirst: String {
        prefix(1).uppercased() + dropFirst()
    }
}

/// What the person chose to do about unsent writes when signing out.
public enum UnsentChoice: Sendable, Hashable {
    /// Send them now, then ask again about any the Marfa did not take.
    case sendFirst
    /// Sign out and leave them in the copy, where they wait for the next sign-in to this Marfa.
    case keepCopy
    /// Take out the writes that will never be sent, keep the rest in the copy, and sign out.
    case discard
    /// Do not sign out.
    case stay

    /// The button's title.
    public var title: String {
        switch self {
        case .sendFirst: "Send Now"
        case .keepCopy: "Keep on This Mac"
        case .discard: "Discard Changes"
        case .stay: "Stay Signed In"
        }
    }
}

/// How a sign-out ended.
public enum SignOutResult: Sendable, Hashable {
    /// Signed out. `kept` writes remain in the copy, and `discarded` were taken out at the person's word.
    case signedOut(kept: Int, discarded: Int)
    /// Still signed in.
    case stayedSignedIn(StayReason)
}

/// Why a sign-out did not happen.
public enum StayReason: Sendable, Hashable {
    /// A text field could not keep its text.
    case textNotKept(FlushReport)
    /// The person chose to stay.
    case chose
    /// The queue could not be read or emptied as asked, so nothing was dropped. The words say why.
    case failed(String)

    /// What to tell the person, or `nil` when they chose to stay and need not be told.
    public var words: String? {
        switch self {
        case .textNotKept(let report): report.failures.map { "\($0.name): \($0.reason)" }.joined(separator: "\n")
        case .chose: nil
        case .failed(let reason): reason
        }
    }
}
