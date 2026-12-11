import BrowserCore
import BrowserDesign
import Foundation
import SwiftUI

/// What the status popover shows of the changes the copy holds, as the parts take it.
enum StatusRows {
    /// The ID of each choice in a refused change's More menu.
    enum Choice {
        static let open = "open"
        static let copy = "copy"
        static let again = "again"
        static let tryAgain = "try-again"
        static let copyValue = "copy-value"
        static let discard = "discard"
    }

    /// The start of the ID of a row that stands for a change set aside, apart from the copy's own IDs.
    static let setAsidePrefix = "set-aside:"

    /// The changes set aside, as rows among those Marfa did not take: the property and its item, why it was not kept,
    /// and Try Again, Copy Value, Discard and Open Item.
    @MainActor static func setAside(_ changes: SetAsideChanges, names: TypeNames) -> [RefusedChange] {
        changes.items.map { item in
            RefusedChange(
                id: setAsidePrefix + item.id.uuidString,
                name: Words.propertyOfItem(item.draft.label, item.draft.itemName), reason: item.problem,
                icon: item.draft.itemType.flatMap { names.entry($0)?.icon },
                family: item.draft.itemType.map { names.family($0) } ?? .of(type: ""),
                actions: [
                    RefusedAction(id: Choice.tryAgain, title: DesignWords.tryAgain.string),
                    RefusedAction(id: Choice.copyValue, title: Words.copyValue.string),
                    RefusedAction(id: Choice.discard, title: Words.discard.string),
                    RefusedAction(id: Choice.open, title: Words.openItem.string),
                ])
        }
    }

    /// The change set aside that a row stands for, or `nil` for a row of the copy's.
    static func setAsideID(of rowID: String) -> UUID? {
        guard rowID.hasPrefix(setAsidePrefix) else { return nil }
        return UUID(uuidString: String(rowID.dropFirst(setAsidePrefix.count)))
    }

    /// The item's name, or Untitled where it has none or the copy does not hold it.
    static func name(of change: HeldChange) -> String {
        guard let title = change.itemTitle, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return Words.untitled.string
        }
        return title
    }

    static func waiting(_ changes: [HeldChange], names: TypeNames) -> [WaitingChange] {
        changes.filter { $0.standing == .waiting }.map { change in
            WaitingChange(
                id: change.id, name: name(of: change), change: change.what, icon: icon(of: change, names: names),
                family: family(of: change, names: names))
        }
    }

    static func refused(_ changes: [HeldChange], names: TypeNames) -> [RefusedChange] {
        changes.filter { $0.standing == .refused }.map { change in
            RefusedChange(
                id: change.id, name: name(of: change), reason: change.reason ?? Words.notSentReason.string,
                icon: icon(of: change, names: names), family: family(of: change, names: names),
                actions: actions(for: change))
        }
    }

    /// The More menu of a refused change: its item, its text and a second try, each only where there is one.
    static func actions(for change: HeldChange) -> [RefusedAction] {
        var actions: [RefusedAction] = []
        if change.canOpen { actions.append(RefusedAction(id: Choice.open, title: Words.openItem.string)) }
        if change.text?.combined != nil { actions.append(RefusedAction(id: Choice.copy, title: Words.copyText.string)) }
        if change.canSendAgain { actions.append(RefusedAction(id: Choice.again, title: DesignWords.sendAgain.string)) }
        return actions
    }

    static func progress(_ catchUp: CatchUp?) -> CatchUpProgress? {
        guard let catchUp, let expected = catchUp.expected, let share = catchUp.share else { return nil }
        return CatchUpProgress(share: share, say: DesignWords.catchUp(catchUp.have, of: expected))
    }

    private static func icon(of change: HeldChange, names: TypeNames) -> String? {
        change.itemType.flatMap { names.entry($0)?.icon }
    }

    private static func family(of change: HeldChange, names: TypeNames) -> TypeFamily {
        change.itemType.map { names.family($0) } ?? .of(type: "")
    }

    /// How many held changes will not go as they are and how many are only waiting, read from the held list.
    ///
    /// The bar, the popover's head and its sections all take their numbers from this, so they agree with the rows. The
    /// keeper's counts say only whether to look.
    struct Tally: Equatable {
        var refused: Int
        var waiting: Int

        init(refused: Int, waiting: Int) {
            self.refused = refused
            self.waiting = waiting
        }

        /// The tally of the held changes and of `setAside` changes set aside, which count as not taken.
        init(_ held: [HeldChange], setAside: Int = 0) {
            refused = held.count { $0.standing == .refused } + setAside
            waiting = held.count { $0.standing == .waiting }
        }

        var isNone: Bool { refused == 0 && waiting == 0 }
    }

    /// How long a change must have waited before the button shows it while the link is up.
    ///
    /// A change made now is sent within moments, so showing it would flicker the button on each autosave.
    static let patience: TimeInterval = 5

    /// Whether the bar shows the button: the link is not fine, a change was refused, or one has waited long enough.
    static func showsButton(status: SyncStatus?, held: [HeldChange], now: Date, setAside: Int = 0) -> Bool {
        if status != nil || setAside > 0 { return true }
        return held.contains { change in
            switch change.standing {
            case .refused: true
            case .waiting: change.queuedAt.map { now.timeIntervalSince($0) >= patience } ?? true
            }
        }
    }

    /// When a waiting change that is not yet shown will have waited long enough, or `nil` when there is none.
    static func nextReveal(held: [HeldChange], now: Date) -> Date? {
        held.compactMap { change -> Date? in
            guard change.standing == .waiting, let queued = change.queuedAt else { return nil }
            let due = queued.addingTimeInterval(patience)
            return due > now ? due : nil
        }.min()
    }

    /// The words on the bar's button: the link's state, else what is refused, else what waits.
    static func barName(status: SyncStatus?, held: [HeldChange], setAside: Int = 0) -> Text {
        if let status { return status.name }
        let tally = Tally(held, setAside: setAside)
        if tally.refused > 0 { return Text(DesignWords.changesNotAccepted(tally.refused)) }
        return Text(DesignWords.changesWaiting(tally.waiting))
    }

    /// Whether the button wears the warning mark, for a link that is down or a change Marfa refused.
    ///
    /// The first catch-up runs with the link up, so it is no warning of its own, but a refused change still is.
    static func barShowsWarning(status: SyncStatus?, held: [HeldChange], setAside: Int = 0) -> Bool {
        if let status, status != .catchingUp { return true }
        return setAside > 0 || held.contains { $0.standing == .refused }
    }
}
