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
        /// The sign-in lacks the permission the write needs. The write goes with each send and the Marfa refuses it
        /// until the sign-in has that permission; signing in again with the same permissions does not change that.
        case needsPermission(MissingGrant)
        /// The Marfa refused it, so it is not sent again.
        case refused
        /// The copy set it aside, so it is not sent again unless it is released, which this app does not do.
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
    static func standing(of write: QueuedWrite) -> Standing {
        switch write.verdict {
        case nil: .waiting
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
    /// How many of the writes the person chose to keep on this Mac the Marfa took while this Mac was signing out.
    public let sentWhileKept: Int

    public init(writes: [HeldWrite], retry: Retry? = nil, sentInstead: Int = 0, sentWhileKept: Int = 0) {
        self.writes = writes
        self.retry = retry
        self.sentInstead = sentInstead
        self.sentWhileKept = sentWhileKept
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
    /// again straight after a discard that took out nothing. With no write left, the person signs out or stays.
    public var choices: [UnsentChoice] {
        guard !writes.isEmpty else { return [.signOut, .stay] }
        var choices: [UnsentChoice] = []
        if writes.contains(where: { $0.standing == .waiting }) { choices.append(.sendFirst) }
        choices.append(.keepCopy)
        if !discards.isEmpty, retry != .nothingDiscarded { choices.append(.discard) }
        choices.append(.stay)
        return choices
    }

    public var title: String {
        writes.isEmpty ? "Some changes reached your Marfa" : "Some changes have not been sent"
    }

    /// Why the question is asked again, which changes the person chose to discard or keep reached the Marfa, what each
    /// kind of unsent write is, then what Keep on This Mac and Discard Changes do with them.
    public var message: String {
        var sentences: [String] = []
        switch retry {
        case .changed?: sentences.append("Discarding changed what is left on this Mac.")
        case .nothingDiscarded?: sentences.append("This Mac could not discard those changes.")
        case nil: break
        }
        if sentInstead > 0 {
            sentences.append(
                "\(Self.changes(sentInstead).capitalizedFirst) you chose to discard reached your Marfa before this Mac "
                    + "could discard \(Self.them(sentInstead)).")
        }
        if sentWhileKept > 0 {
            sentences.append(
                "\(Self.changes(sentWhileKept).capitalizedFirst) you chose to keep on this Mac reached your Marfa while "
                    + "this Mac was signing out.")
        }
        let waiting = writes.count { $0.standing == .waiting }
        if waiting > 0 {
            sentences.append(
                "\(Self.changes(waiting).capitalizedFirst) \(Self.have(waiting)) not reached your Marfa yet.")
        }
        let forSignIn = writes.count { $0.standing == .waitingForSignIn }
        if forSignIn > 0 {
            sentences.append(
                "\(Self.changes(forSignIn).capitalizedFirst) can be sent only after you sign in to this Marfa again.")
        }
        let permission = writes.compactMap { write -> MissingGrant? in
            if case .needsPermission(let grant) = write.standing { grant } else { nil }
        }
        if !permission.isEmpty {
            let missing = Self.list(Array(Set(permission.map(Self.words))).sorted())
            sentences.append(
                "Your sign-in does not allow \(missing), so your Marfa does not accept "
                    + "\(Self.changes(permission.count)).")
        }
        let refused = writes.count { $0.standing == .refused }
        if refused > 0 {
            sentences.append(
                "Your Marfa refused \(Self.changes(refused)), so this Mac will not send \(Self.them(refused)).")
        }
        let held = writes.count { $0.standing == .held }
        if held > 0 {
            sentences.append("This Mac set aside \(Self.changes(held)) and will not send \(Self.them(held)).")
        }
        let behind = writes.count {
            if case .waitingOn = $0.standing { true } else { false }
        }
        if behind > 0 {
            sentences.append(
                "\(Self.changes(behind).capitalizedFirst) \(Self.depend(behind)) on changes that will not be sent, "
                    + "so this Mac will not send \(Self.them(behind)) either.")
        }
        if !willSend.isEmpty {
            sentences.append(
                "If you keep changes on this Mac, the ones that can still be sent go after you sign in to this Marfa "
                    + "again.")
        }
        let discards = discards.count
        if discards > 0, retry != .nothingDiscarded {
            let kept = writes.count - discards
            let rest = kept > 0 ? " and keeps the other \(kept == 1 ? "one" : String(kept)) on this Mac" : ""
            sentences.append("Discard Changes removes \(Self.changes(discards)) that will not be sent\(rest).")
        }
        return sentences.joined(separator: " ")
    }

    private static func changes(_ count: Int) -> String {
        count == 1 ? "one change" : "\(count) changes"
    }

    private static func have(_ count: Int) -> String {
        count == 1 ? "has" : "have"
    }

    private static func depend(_ count: Int) -> String {
        count == 1 ? "depends" : "depend"
    }

    private static func them(_ count: Int) -> String {
        count == 1 ? "it" : "them"
    }

    static func words(for grant: MissingGrant) -> String {
        let verb = grant.level == .read ? "reading" : "changing"
        switch grant.kind {
        case .type: return "\(verb) items of type \(grant.name)"
        case .edgeType: return "\(verb) links of type \(grant.name)"
        case .extension: return "\(verb) \(grant.name) data"
        }
    }

    private static func list(_ parts: [String]) -> String {
        switch parts.count {
        case 0: ""
        case 1: parts[0]
        default: parts.dropLast().joined(separator: ", ") + " or " + (parts.last ?? "")
        }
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
    /// Sign out and leave them in the copy, where those that can still be sent go after the next sign-in to this Marfa,
    /// or ask again when the Marfa took one of them while the person chose.
    case keepCopy
    /// Take out the writes ``SignOutQuestion/discards`` names and keep the rest in the copy, then sign out, or ask again
    /// when what is left stands differently from what the question said.
    case discard
    /// Sign out, offered when no write is left to keep or discard.
    case signOut
    /// Do not sign out.
    case stay

    /// The button's title.
    public var title: String {
        switch self {
        case .sendFirst: "Send Now"
        case .keepCopy: "Keep on This Mac"
        case .discard: "Discard Changes"
        case .signOut: "Sign Out"
        case .stay: "Stay Signed In"
        }
    }
}

/// How a sign-out ended.
public enum SignOutResult: Sendable, Hashable {
    /// Signed out. `kept` writes remain in the copy, and `discarded` left it when the person chose Discard Changes.
    ///
    /// `kept` is counted at the last read of the queue, so it includes a write that a send already under way carried
    /// after that read and before the copy closed.
    ///
    /// A create the copy set aside whose earlier send reached the Marfa leaves the copy as accepted when discarded, and
    /// is counted in `discarded` although the Marfa keeps it.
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
        case .textNotKept(let report):
            report.failures.map { "\($0.name): \($0.reason)" }.joined(separator: "\n")
        case .chose:
            nil
        case .failed(let reason):
            reason
        }
    }
}
