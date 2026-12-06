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
    }

    /// The item's name, or Untitled where it has none or the copy does not hold it.
    static func name(of change: HeldChange) -> String {
        guard let title = change.itemTitle, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return Words.untitled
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
                id: change.id, name: name(of: change), reason: change.reason ?? Words.notSentReason,
                icon: icon(of: change, names: names), family: family(of: change, names: names),
                actions: actions(for: change))
        }
    }

    /// The More menu of a refused change: its item, its text and a second try, each only where there is one.
    static func actions(for change: HeldChange) -> [RefusedAction] {
        var actions: [RefusedAction] = []
        if change.itemID != nil { actions.append(RefusedAction(id: Choice.open, title: Words.openItem)) }
        if change.text?.combined != nil { actions.append(RefusedAction(id: Choice.copy, title: Words.copyText)) }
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

    /// The words on the bar's button: the link's state, else what is refused, else what waits.
    static func barName(status: SyncStatus?, counts: ChangeCounts) -> Text {
        if let status { return status.name }
        if counts.refused > 0 { return Text(DesignWords.changesNotAccepted(counts.refused)) }
        return Text(DesignWords.changesWaiting(counts.waiting))
    }

    /// Whether the button wears the warning mark, for a link that is down or a change Marfa refused.
    static func barShowsWarning(status: SyncStatus?, counts: ChangeCounts) -> Bool {
        if let status { return status != .catchingUp }
        return counts.refused > 0
    }
}
