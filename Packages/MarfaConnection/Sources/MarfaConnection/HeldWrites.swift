import BrowserCore
import Foundation
import Marfa

/// One write the copy holds that the Marfa has not taken.
public struct HeldWrite: Sendable, Hashable, Identifiable {
    /// Where a write stands.
    public enum Standing: Sendable, Hashable {
        /// The Marfa has not answered it.
        case waiting
        /// The Marfa refused it.
        case refused
        /// It is held, and not sent until something changes.
        case held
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

/// What the person chose to do about unsent writes when signing out.
public enum UnsentChoice: Sendable, Hashable {
    /// Send them now, then ask again about any the Marfa did not take.
    case sendFirst
    /// Sign out and leave them in the copy, where they wait for the next sign-in to this Marfa.
    case keepCopy
    /// Take out those that can be taken out (refused and held ones), and sign out. A write the Marfa has not answered
    /// cannot be taken out, so it stays in the copy.
    case discard
    /// Do not sign out.
    case stay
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
}
