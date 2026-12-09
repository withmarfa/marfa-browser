import BrowserCore
import Foundation
import Marfa

/// One write the copy holds that the Marfa has not taken.
public struct HeldWrite: Sendable, Hashable, Identifiable {
    /// Where a write stands.
    public enum Standing: Sendable, Hashable {
        /// The Marfa has not answered it, or it is blocked on a spent key, which the driver releases once by itself
        /// and sends again. A write the driver has already released once and the Marfa blocked again also stands here,
        /// because a write alone cannot tell the first block from the repeat.
        case waiting
        /// The Marfa did not accept the sign-in, so it goes once the person signs in again.
        case waitingForSignIn
        /// The sign-in lacks the permission the write needs. The write goes with each send and the Marfa refuses it
        /// until the sign-in has that permission; signing in again with the same permissions does not change that.
        case needsPermission(MissingGrant)
        /// The Marfa refused it, so it is not sent again.
        case refused
        /// The copy set it aside, so it is not sent again unless the person releases it with Send Again.
        case held
        /// It cannot go without the write `id`, which will not be sent, so it will not be sent either.
        case waitingOn(String)

        /// Whether the write will still be sent without anyone changing it or the sign-in's permissions.
        public var willSend: Bool {
            switch self {
            case .waiting, .waitingForSignIn: true
            case .needsPermission, .refused, .held, .waitingOn: false
            }
        }
    }

    public let id: String
    public let itemID: String?
    public let kind: WriteKind
    public let standing: Standing
    /// Where the write stands by its own answer alone, whatever it waits on.
    public let own: Standing
    /// The writes this one cannot go without.
    public let dependsOn: [String]

    /// - Parameter own: Where the write stands by its own answer alone; `nil` takes `standing`.
    public init(
        id: String, itemID: String?, kind: WriteKind, standing: Standing, own: Standing? = nil,
        dependsOn: [String] = []
    ) {
        self.id = id
        self.itemID = itemID
        self.kind = kind
        self.standing = standing
        self.own = own ?? standing
        self.dependsOn = dependsOn
    }

    /// The writes in `queue` that the Marfa has not taken, each standing as the queue around it decides.
    ///
    /// A write that cannot go without one that will not be sent waits on it for ever, whatever its own answer says, so
    /// it stands as waiting on that write. A write that can only go after a sign-in waits for the sign-in too.
    static func unsent(in queue: [QueuedWrite]) -> [HeldWrite] {
        let unsent = queue.filter(isUnsent)
        let own = Dictionary(unsent.map { ($0.id, standing(of: $0)) }, uniquingKeysWith: { first, _ in first })
        let dependsOn = Dictionary(unsent.map { ($0.id, $0.dependsOn) }, uniquingKeysWith: { first, _ in first })

        func resolved(_ id: String, _ seen: Set<String>) -> Standing? {
            guard let standing = own[id] else { return nil }
            guard standing.willSend else { return standing }
            var result = standing
            for waited in dependsOn[id] ?? [] where !seen.contains(waited) {
                switch resolved(waited, seen.union([id])) {
                case nil, .waiting?: continue
                case .waitingForSignIn?: result = .waitingForSignIn
                case .needsPermission?, .refused?, .held?: return .waitingOn(waited)
                case .waitingOn(let root)?: return .waitingOn(root)
                }
            }
            return result
        }

        return unsent.map { write in
            HeldWrite(
                id: write.id, itemID: write.itemId, kind: write.kind,
                standing: resolved(write.id, []) ?? standing(of: write), own: standing(of: write),
                dependsOn: write.dependsOn)
        }
    }

    /// Where `write` stands by its own answer alone.
    ///
    /// A write blocked on a spent key stands as waiting, though the driver releases it only once.
    static func standing(of write: QueuedWrite) -> Standing {
        switch write.verdict {
        case nil: .waiting
        case .blocked(.keySpent, _)?: .waiting
        case .blocked(.credentialRefused, let refusal)?:
            if let grant = refusal?.grant { .needsPermission(grant) } else { .waitingForSignIn }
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

    /// The question the driver asks, in the app's terms.
    init(_ question: CopyDriver.SignOutQuestion, host: String? = nil) {
        let retry: Retry? =
            switch question.retry {
            case .changed?: .changed
            case .nothingDiscarded?: .nothingDiscarded
            case nil: nil
            }
        self.init(
            writes: HeldWrite.unsent(in: question.writes), retry: retry, sentInstead: question.sentInstead, host: host)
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
        retry == nil && sentInstead == 0 && !writes.isEmpty && writes.allSatisfy(\.standing.willSend)
    }

    /// The writes that will still be sent: now, or once the person signs in again.
    public var willSend: [HeldWrite] { writes.filter(\.standing.willSend) }

    /// The writes that will not be sent as they are.
    public var neverSends: [HeldWrite] { writes.filter { !$0.standing.willSend } }

    /// The writes Discard Changes takes out, counted by what the copy does when asked.
    ///
    /// Withdrawing a write the copy set aside refuses every write that waits on it and has no answer yet or is held,
    /// directly or through another such write, whatever else it also waits on. A refused write is then taken out unless
    /// a write that stays unanswered or held still waits on it, which the copy does not allow. A write that needs a
    /// permission stays, since the copy cannot take it out, and so does a write that waits only on writes that stay.
    public var discards: [HeldWrite] {
        let known = Dictionary(writes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var waiters: [String: [String]] = [:]
        for write in writes {
            for waited in write.dependsOn { waiters[waited, default: []].append(write.id) }
        }
        let withdrawn = Set(writes.filter { $0.own == .held }.map(\.id))
        var refused = Set(writes.filter { $0.own == .refused }.map(\.id))
        var reached = Array(withdrawn)
        var seen = withdrawn
        while let id = reached.popLast() {
            for waiter in waiters[id] ?? [] where !seen.contains(waiter) {
                guard let write = known[waiter], write.own != .refused else { continue }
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
        if isWaitingOnly {
            return writes.contains { $0.standing == .waiting } ? [.signOut, .sendFirst, .stay] : [.signOut, .stay]
        }
        var choices: [UnsentChoice] = []
        if writes.contains(where: { $0.standing == .waiting }) { choices.append(.sendFirst) }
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

    /// Why the question is asked again, which changes the person chose to discard or keep reached the Marfa, what each
    /// kind of unsent write is, then what Keep on This Mac and Discard Changes do with them.
    public var message: String {
        if isWaitingOnly {
            let host = host ?? Words.heldThisMarfa.string
            return writes.count == 1 ? Words.heldStayOne(host) : Words.heldStayMany(host)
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
        let waiting = writes.count { $0.standing == .waiting }
        if waiting > 0 {
            sentences.append(Words.heldWaiting(waiting))
        }
        let forSignIn = writes.count { $0.standing == .waitingForSignIn }
        if forSignIn > 0 {
            sentences.append(Words.heldForSignIn(forSignIn))
        }
        let permission = writes.compactMap { write -> MissingGrant? in
            if case .needsPermission(let grant) = write.standing { grant } else { nil }
        }
        if !permission.isEmpty {
            let missing = Self.list(Array(Set(permission.map(Self.words))).sorted())
            sentences.append(Words.heldPermission(missing, changes: Self.changes(permission.count)))
        }
        let refused = writes.count { $0.standing == .refused }
        if refused > 0 {
            sentences.append(Words.heldRefused(refused))
        }
        let held = writes.count { $0.standing == .held }
        if held > 0 {
            sentences.append(Words.heldSetAside(held))
        }
        let behind = writes.count {
            if case .waitingOn = $0.standing { true } else { false }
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
            let rest = kept > 0 ? Words.heldDiscardKeeps(kept) : ""
            sentences.append(Words.heldDiscardRemoves(Self.changes(discards), keeping: rest))
        }
        return sentences.joined(separator: " ")
    }

    private static func changes(_ count: Int) -> String {
        Words.heldChanges(count)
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

    private static func list(_ parts: [String]) -> String {
        switch parts.count {
        case 0: ""
        case 1: parts[0]
        default: Words.heldList(parts.dropLast().joined(separator: ", "), or: parts.last ?? "")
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
    case signedOut(kept: Int, discarded: Int, reached: [ReachedItem] = [])
    /// Still signed in.
    case stayedSignedIn(StayReason)
}

/// An item made on this Mac whose create the person chose to discard, though it had already reached the Marfa, so it
/// is still there.
public struct ReachedItem: Sendable, Hashable {
    public let id: String
    /// The item's title, empty when it has none.
    public let title: String

    public init(id: String, title: String) {
        self.id = id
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
            report.failures.map { Words.signOutFailureLine($0.name, reason: $0.reason) }.joined(separator: "\n")
        case .chose:
            nil
        case .failed(let reason):
            reason
        }
    }
}
