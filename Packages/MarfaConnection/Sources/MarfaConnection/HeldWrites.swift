import BrowserCore
import Foundation
import Marfa

/// One write the copy holds that the Marfa has not taken, and where the driver says it stands.
public struct HeldWrite: Sendable, Hashable, Identifiable {
    public let id: String
    public let itemID: String?
    /// Where the write stands, as ``CopyDriver/standings(of:)`` says for the queue it was read in.
    public let standing: WriteStanding
    /// The writes this one cannot go without.
    public let dependsOn: [String]

    public init(id: String, itemID: String?, standing: WriteStanding, dependsOn: [String] = []) {
        self.id = id
        self.itemID = itemID
        self.standing = standing
        self.dependsOn = dependsOn
    }

    /// The writes in `queue` that `standings` places, in the queue's order: those the Marfa has not taken.
    ///
    /// Pass the standings the driver gives for this same `queue`, so each unsent write has one.
    static func unsent(in queue: [QueuedWrite], by standings: [String: WriteStanding]) -> [HeldWrite] {
        queue.compactMap { write in
            standings[write.id].map {
                HeldWrite(id: write.id, itemID: write.itemId, standing: $0, dependsOn: write.dependsOn)
            }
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

extension WriteStanding {
    /// Whether a send now carries the write: it has no answer yet, or the driver releases it once and sends it.
    var sendsNow: Bool { self == .willSend || self == .willRelease }

    /// Whether Discard Changes withdraws the write itself: the copy set it aside, so this driver does not send it.
    ///
    /// The driver withdraws no write blocked for a refused sign-in. A write blocked on a spent key goes once more with
    /// the next driver, which does not know this one released it.
    var isWithdrawn: Bool {
        switch self {
        case .dead: true
        case .blocked(let reason): reason != .credentialRefused
        case .willSend, .willRelease, .waitsForSignIn, .needsPermission, .sourceUnclaimed, .waitsOn, .refused: false
        }
    }
}

/// What to ask the person before signing out of a Marfa whose copy holds writes the Marfa has not taken.
///
/// It separates the writes that will still be sent from those that will not, offers only the choices that apply, and
/// says in words for the person to read exactly what each choice does.
public struct SignOutQuestion: Sendable, Hashable {
    /// Why the question is asked again after the person chose Discard Changes.
    public enum Retry: Sendable, Hashable {
        /// Discarding took out some writes and left others standing differently from what the question said.
        case changed
        /// The copy took out none of the writes, so Discard Changes is not offered again.
        case nothingDiscarded
    }

    /// Every write the Marfa has not taken.
    public let writes: [HeldWrite]
    /// Why the question is asked again, or `nil` the first time.
    public let retry: Retry?
    /// How many of the writes the person chose to discard the Marfa took before this Mac could discard them.
    public let sentInstead: Int
    /// The host of the Marfa being signed out of, such as `mira.marfa.so`, or `nil` when it is not known.
    public let host: String?

    public init(writes: [HeldWrite], retry: Retry? = nil, sentInstead: Int = 0, host: String? = nil) {
        self.writes = writes
        self.retry = retry
        self.sentInstead = sentInstead
        self.host = host
    }

    /// The question the driver asks, in the app's terms, with each write where `standings` places it.
    ///
    /// - Parameter standings: What ``CopyDriver/standings(of:)`` says of the question's writes.
    init(_ question: CopyDriver.SignOutQuestion, standings: [String: WriteStanding], host: String? = nil) {
        let retry: Retry? =
            switch question.retry {
            case .changed?: .changed
            case .nothingDiscarded?: .nothingDiscarded
            case nil: nil
            }
        self.init(
            writes: HeldWrite.unsent(in: question.writes, by: standings), retry: retry,
            sentInstead: question.sentInstead, host: host)
    }

    /// What the driver does for `choice`.
    func decision(for choice: UnsentChoice) -> CopyDriver.SignOutDecision {
        switch choice {
        case .sendFirst: .sendFirst
        case .keepCopy, .signOut: .keepStore
        case .discard: .discard(Set(discards.map(\.id)))
        case .stay: .cancel
        }
    }

    /// Whether every write is only waiting to be sent, the first time the question is asked.
    ///
    /// Signing out then loses nothing: each write stays on this Mac and goes after the next sign-in to this Marfa. So the
    /// question is the short one, Sign Out or Cancel, with Send Now beside them while a write could go now.
    public var isWaitingOnly: Bool {
        retry == nil && sentInstead == 0 && !writes.isEmpty && writes.allSatisfy(\.standing.willBeSent)
    }

    /// The writes that will still be sent: now, or once the person signs in again.
    public var willSend: [HeldWrite] { writes.filter(\.standing.willBeSent) }

    /// The writes this driver will not send as they are.
    var neverSends: [HeldWrite] { writes.filter { !$0.standing.willBeSent } }

    /// The writes Discard Changes takes out, counted by what the copy does when asked.
    ///
    /// Withdrawing a write the copy set aside refuses every write that waits on it and has no answer yet or is held,
    /// directly or through another such write, whatever else it also waits on. A refused write is then taken out unless
    /// a write that stays unanswered or held still waits on it, which the copy does not allow. A write that needs a
    /// permission or a source stays, since the copy cannot take it out, and so does a write that waits only on writes
    /// that stay, and one the driver will still send, such as one blocked on a spent key it has not released yet.
    public var discards: [HeldWrite] {
        let known = Dictionary(writes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var waiters: [String: [String]] = [:]
        for write in writes {
            for waited in write.dependsOn { waiters[waited, default: []].append(write.id) }
        }
        let withdrawn = Set(writes.filter(\.standing.isWithdrawn).map(\.id))
        var refused = Set(writes.filter { $0.standing == .refused }.map(\.id))
        var reached = Array(withdrawn)
        var seen = withdrawn
        while let id = reached.popLast() {
            for waiter in waiters[id] ?? [] where !seen.contains(waiter) {
                guard let write = known[waiter], write.standing != .refused else { continue }
                seen.insert(waiter)
                reached.append(waiter)
                if !withdrawn.contains(waiter) { refused.insert(waiter) }
            }
        }
        let staying = Set(known.keys).subtracting(withdrawn).subtracting(refused)
        return writes.filter { write in
            if withdrawn.contains(write.id) { return true }
            guard refused.contains(write.id) else { return false }
            return (waiters[write.id] ?? []).allSatisfy { !staying.contains($0) }
        }
    }

    /// The choices that apply, in the order to show them.
    ///
    /// Sending is offered only for writes that a send can carry, and discarding only for writes it can take out, and not
    /// again straight after a discard that took out nothing. With no write left, the person signs out or stays; with
    /// every write still to send, the person signs out, sends now while a write could go, or stays.
    public var choices: [UnsentChoice] {
        guard !writes.isEmpty else { return [.signOut, .stay] }
        let sendsNow = writes.contains(where: \.standing.sendsNow)
        if isWaitingOnly { return sendsNow ? [.signOut, .sendFirst, .stay] : [.signOut, .stay] }
        var choices: [UnsentChoice] = []
        if sendsNow { choices.append(.sendFirst) }
        choices.append(.keepCopy)
        if !discards.isEmpty, retry != .nothingDiscarded { choices.append(.discard) }
        choices.append(.stay)
        return choices
    }

    public var title: String {
        if isWaitingOnly { return Words.heldTitleWaiting(writes.count) }
        return writes.isEmpty ? Words.heldTitleReached.string : Words.heldTitleNotSent.string
    }

    /// The title of the button for `choice`, which is Cancel in the short question.
    public func title(of choice: UnsentChoice) -> String {
        choice == .stay && isWaitingOnly ? Words.choiceCancel.string : choice.title
    }

    /// What to tell the person about the unsent writes.
    ///
    /// It says why the question is asked again, which changes the person chose to discard or keep reached the Marfa,
    /// what each kind of unsent write is, then what Keep on This Mac and Discard Changes do with them. Each sentence is
    /// its own key, and only the sentences that apply are joined with a space.
    public var message: String {
        if isWaitingOnly {
            let host = host ?? Words.heldThisMarfa.string
            return Words.heldStay(writes.count, host: host)
        }
        var sentences: [String] = []
        switch retry {
        case .changed?: sentences.append(Words.heldRetryChanged.string)
        case .nothingDiscarded?: sentences.append(Words.heldRetryNothing.string)
        case nil: break
        }
        if sentInstead > 0 {
            sentences.append(Words.heldSentInstead(sentInstead))
        }
        var waiting = 0
        var forSignIn = 0
        var missing: [String] = []
        var unclaimed: [String] = []
        var refused = 0
        var setAside = 0
        var keySpent = 0
        var behind = 0
        for write in writes {
            switch write.standing {
            case .willSend, .willRelease: waiting += 1
            case .waitsForSignIn: forSignIn += 1
            case .needsPermission(let grant): missing.append(Self.words(for: grant))
            case .sourceUnclaimed(let source): unclaimed.append(source)
            case .refused: refused += 1
            case .blocked(.keySpent): keySpent += 1
            case .dead, .blocked: setAside += 1
            case .waitsOn: behind += 1
            }
        }
        if waiting > 0 {
            sentences.append(Words.heldWaiting(waiting))
        }
        if forSignIn > 0 {
            sentences.append(Words.heldForSignIn(forSignIn))
        }
        if !missing.isEmpty {
            let named = Set(missing).sorted().formatted(.list(type: .or))
            sentences.append(Words.heldPermission(named, count: missing.count))
        }
        if !unclaimed.isEmpty {
            let sources = Set(unclaimed).sorted().formatted(.list(type: .and))
            sentences.append(Words.heldSource(sources, count: unclaimed.count))
        }
        if refused > 0 {
            sentences.append(Words.heldRefused(refused))
        }
        if setAside > 0 {
            sentences.append(Words.heldSetAside(setAside))
        }
        if keySpent > 0 {
            sentences.append(Words.heldKeySpent(keySpent))
        }
        if behind > 0 {
            sentences.append(Words.heldBehind(behind))
        }
        if !willSend.isEmpty {
            sentences.append(Words.heldKeptWillSend.string)
        }
        let discards = discards.count
        if discards > 0, retry != .nothingDiscarded {
            let kept = writes.count - discards
            sentences.append(
                kept > 0
                    ? Words.heldDiscardRemovesKeeping(discards, kept: kept) : Words.heldDiscardRemoves(discards))
        }
        return sentences.joined(separator: " ")
    }

    static func words(for grant: MissingGrant) -> String {
        let reading = grant.level == .read
        switch grant.kind {
        case .type: return reading ? Words.grantReadingType(grant.name) : Words.grantChangingType(grant.name)
        case .edgeType: return reading ? Words.grantReadingLinks(grant.name) : Words.grantChangingLinks(grant.name)
        case .extension:
            return reading ? Words.grantReadingExtension(grant.name) : Words.grantChangingExtension(grant.name)
        }
    }
}

/// What the person chose to do about unsent writes when signing out.
public enum UnsentChoice: Sendable, Hashable {
    /// Send them now, then ask again about any the Marfa did not take.
    case sendFirst
    /// Sign out and leave them in the copy, where those that can still be sent go after the next sign-in to this Marfa,
    /// or ask again when one of them stands differently by the time this Mac signs out.
    case keepCopy
    /// Take out the writes ``SignOutQuestion/discards`` names and keep the rest in the copy, then sign out, or ask again
    /// when what is left stands differently from what the question said.
    case discard
    /// Sign out, offered when no write is left, or when every write is still to send and stays on this Mac.
    case signOut
    /// Do not sign out.
    case stay

    /// The button's title.
    public var title: String {
        switch self {
        case .sendFirst: Words.choiceSendFirst.string
        case .keepCopy: Words.choiceKeepCopy.string
        case .discard: Words.choiceDiscard.string
        case .signOut: Words.choiceSignOut.string
        case .stay: Words.choiceStay.string
        }
    }
}

/// How a sign-out ended.
public enum SignOutResult: Sendable, Hashable {
    /// Signed out. `kept` writes remain in the copy, and `discarded` left it when the person chose Discard Changes.
    ///
    /// `kept` is counted in the store once the copy has closed.
    ///
    /// A create the copy set aside whose earlier send reached the Marfa leaves the copy as accepted when discarded, and
    /// is counted in `discarded` although the Marfa keeps it. `reached` names each such item, so the person can be told
    /// it stays on their Marfa.
    ///
    /// `endedAtMarfa` is `false` when the Marfa did not confirm that it ended the sign-in, so it may still list it.
    case signedOut(kept: Int, discarded: Int, reached: [ReachedItem] = [], endedAtMarfa: Bool = true)
    /// Still signed in.
    case stayedSignedIn(StayReason)
}

/// An item made on this Mac whose create the person chose to discard, though it had already reached the Marfa, so it
/// is still there.
public struct ReachedItem: Sendable, Hashable {
    /// The item's title, empty when it has none.
    public let title: String

    public init(title: String) {
        self.title = title
    }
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
        case .textNotKept(let report):
            (report.failures + report.unfinished).map { Words.signOutFailureLine($0.name, reason: $0.reason) }
                .joined(separator: "\n")
        case .chose:
            nil
        case .failed(let reason):
            reason
        }
    }
}
