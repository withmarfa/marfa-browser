import SwiftUI

/// A change waiting to be sent, as a row in the status popover.
public struct WaitingChange: Identifiable, Sendable {
    public var id: String
    public var name: String
    /// What changed, such as Text, New or Tag.
    public var change: String
    /// The item type's icon ID, such as `lucide:sticky-note`.
    public var icon: String?
    public var family: TypeFamily

    public init(id: String, name: String, change: String, icon: String?, family: TypeFamily) {
        self.id = id
        self.name = name
        self.change = change
        self.icon = icon
        self.family = family
    }
}

/// A change Marfa did not take, as a row in the status popover.
public struct RefusedChange: Identifiable, Sendable {
    public var id: String
    public var name: String
    /// Why Marfa did not take it, in orange under the name.
    public var reason: String
    public var icon: String?
    public var family: TypeFamily
    /// What the More menu offers, in order.
    ///
    /// With none, the row has no menu.
    public var actions: [RefusedAction]

    public init(
        id: String, name: String, reason: String, icon: String?, family: TypeFamily, actions: [RefusedAction] = []
    ) {
        self.id = id
        self.name = name
        self.reason = reason
        self.icon = icon
        self.family = family
        self.actions = actions
    }
}

/// One thing a person can do with a change Marfa did not take, as an item of its More menu.
public struct RefusedAction: Identifiable, Sendable {
    public var id: String
    /// The item's name in the menu.
    public var title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}

/// How far the first catch-up has come.
public struct CatchUpProgress: Sendable {
    /// The share that is here, from 0 to 1.
    public var share: Double
    /// What it says under the bar, such as `Words.catchUp(1240, of: 4812)`.
    public var say: LocalizedStringResource

    public init(share: Double, say: LocalizedStringResource) {
        self.share = share
        self.say = say
    }
}

/// One small button in the popover's foot.
public struct StatusAction: Identifiable {
    public var id: String
    public var title: Text
    public var perform: @MainActor () -> Void

    public init(id: String, title: Text, perform: @escaping @MainActor () -> Void) {
        self.id = id
        self.title = title
        self.perform = perform
    }
}

/// What the popover under the bar's status button holds: what is wrong and what still works, then what waits, then
/// the actions and when Marfa was last reached.
///
/// It is 340 wide, 14 in at the top and foot and 16 at the sides, with its parts 10 apart. Show it with the system's
/// own `popover`, which draws the ground, the corners and the shadow; this is its content. In order:
///
/// - The head: what is wrong in the headline style, with what still works under it, in the quiet gray.
/// - `progress`, for the first catch-up: a bar 4 high, with how many items are here under it.
/// - `refused`: the changes Marfa did not take, each with its reason in orange, in full, and a More menu. Past
///   `PartSize.statusRefusedList` high, the list scrolls.
/// - `waiting`: what waits, a hairline above, a row of 28 for each change. Five show, then a quiet row says how
///   many more.
/// - The foot: small buttons, and at the right when Marfa was last reached.
///
/// With nothing waiting there is no hairline and no list. Orange says that something needs the person; it is never
/// red.
///
/// VoiceOver moves to the head as the popover opens. Each refused change reads as its name and reason together, and
/// offers its More menu's choices as its actions.
public struct StatusPopover: View {
    private let title: Text
    private let detail: Text?
    private let progress: CatchUpProgress?
    private let refusedHeading: Text?
    private let refusedNote: Text?
    private let refused: [RefusedChange]
    private let onRefused: @MainActor (RefusedChange.ID, RefusedAction.ID) -> Void
    private let waitingHeading: Text?
    private let waiting: [WaitingChange]
    private let actions: [StatusAction]
    private let note: Text?
    @AccessibilityFocusState private var headHasFocus: Bool

    /// Creates the popover.
    ///
    /// - Parameters:
    ///   - title: What is wrong.
    ///   - detail: What still works.
    ///   - progress: The first catch-up, if it is under way.
    ///   - refusedHeading: The heading over the changes Marfa did not take.
    ///   - refusedNote: Under that heading, what happens to the words of those changes, in the quiet gray.
    ///   - refused: The changes Marfa did not take.
    ///   - onRefused: The ID of the action a person chose from a change's More menu.
    ///   - waitingHeading: The heading over what waits, such as `Words.changesWaiting(3)`.
    ///   - waiting: The changes that wait.
    ///   - actions: The foot's small buttons, such as Try Again.
    ///   - note: When Marfa was last reached, such as `Words.updated(.now)`.
    public init(
        title: Text, detail: Text? = nil, progress: CatchUpProgress? = nil, refusedHeading: Text? = nil,
        refusedNote: Text? = nil, refused: [RefusedChange] = [],
        onRefused: @escaping @MainActor (RefusedChange.ID, RefusedAction.ID) -> Void = {
            _, _ in
        }, waitingHeading: Text? = nil, waiting: [WaitingChange] = [], actions: [StatusAction] = [], note: Text? = nil
    ) {
        self.title = title
        self.detail = detail
        self.progress = progress
        self.refusedHeading = refusedHeading
        self.refusedNote = refusedNote
        self.refused = refused
        self.onRefused = onRefused
        self.waitingHeading = waitingHeading
        self.waiting = waiting
        self.actions = actions
        self.note = note
    }

    /// The changes the list shows, and how many more it only counts.
    static func shown(of count: Int) -> (shown: Int, more: Int) {
        let shown = min(count, PartSize.popoverRows)
        return (shown, count - shown)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.related) {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                title.textStyle(.headline).accessibilityFocused($headHasFocus)
                if let detail {
                    detail.textStyle(.callout).foregroundStyle(DesignColor.textSecondary)
                }
            }
            if let progress {
                progressBar(progress)
            }
            if !refused.isEmpty {
                rule
                if let refusedHeading {
                    refusedHeading.textStyle(.headline)
                }
                if let refusedNote {
                    refusedNote.textStyle(.callout).foregroundStyle(DesignColor.textSecondary)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.step6) {
                        ForEach(refused) { change in
                            refusedRow(change)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scaledFrame(maxHeight: PartSize.statusRefusedList)
            }
            if !waiting.isEmpty {
                rule
                if let waitingHeading {
                    waitingHeading.textStyle(.headline)
                }
                VStack(alignment: .leading, spacing: 0) {
                    let counts = StatusPopover.shown(of: waiting.count)
                    ForEach(waiting.prefix(counts.shown)) { change in
                        HStack(spacing: Spacing.step8) {
                            TypeIcon(change.icon, family: change.family)
                            Text(verbatim: change.name)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(verbatim: change.change)
                                .textStyle(.callout)
                                .foregroundStyle(DesignColor.textSecondary)
                        }
                        .scaledFrame(height: RowHeight.small)
                    }
                    if counts.more > 0 {
                        Text(Words.andMore(counts.more))
                            .foregroundStyle(DesignColor.textSecondary)
                            .scaledFrame(height: RowHeight.small)
                    }
                }
            }
            if !actions.isEmpty || note != nil {
                HStack(spacing: Spacing.step6) {
                    ForEach(actions) { action in
                        CommandButton(isSmall: true, minimumWidth: 0, action: action.perform) { action.title }
                    }
                    Spacer(minLength: 0)
                    if let note {
                        note.textStyle(.callout).foregroundStyle(DesignColor.textSecondary)
                    }
                }
            }
        }
        .textStyle(.body)
        .foregroundStyle(DesignColor.text)
        .padding(.vertical, Spacing.statusInset)
        .padding(.horizontal, Spacing.step16)
        .scaledFrame(width: PartSize.statusPopover, alignment: .leading)
        .onAppear { headHasFocus = true }
    }

    private var rule: some View {
        Divider()
    }

    private func progressBar(_ progress: CatchUpProgress) -> some View {
        VStack(alignment: .leading, spacing: Spacing.step6) {
            ProgressView(value: min(max(progress.share, 0), 1))
                .progressViewStyle(.linear)
            Text(progress.say)
                .textStyle(.callout)
                .monospacedDigit()
                .foregroundStyle(DesignColor.textSecondary)
        }
    }

    private func refusedRow(_ change: RefusedChange) -> some View {
        HStack(alignment: .top, spacing: Spacing.step8) {
            TypeIcon(change.icon, family: change.family)
                .padding(.top, Spacing.tight)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.hairline) {
                Text(verbatim: change.name).lineLimit(2).truncationMode(.tail)
                // A popover sizes itself to its content's ideal height, which a wrapping text gives only when fixed.
                Text(verbatim: change.reason)
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.needsYou)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityActions {
                ForEach(change.actions) { action in
                    Button(action.title) { onRefused(change.id, action.id) }
                }
            }
            if !change.actions.isEmpty {
                IconMenu(
                    .more, .more, size: .small, iconSize: PartSize.smallIcon,
                    spokenName: Text(Words.moreFor(change.name))
                ) {
                    ForEach(change.actions) { action in
                        Button(action.title) { onRefused(change.id, action.id) }
                    }
                }
            }
        }
    }
}

#if DEBUG
struct StatusPopoverGallery: View {
    var body: some View {
        HStack(alignment: .top, spacing: Spacing.step24) {
            popover {
                StatusPopover(
                    title: Text(Words.cantConnect), detail: Text(Words.cantConnectDetail),
                    waitingHeading: Text(Words.changesWaiting(7)),
                    waiting: [
                        change("1", "Lisbon in May: what we decided", "Text", "lucide:sticky-note", "core.note"),
                        change("2", "Book flights to Lisbon", "New", "lucide:square-check-big", "core.task"),
                        change(
                            "3", "Raindrop export, the long one with a name that is cut", "Tag", "lucide:bookmark",
                            "core.bookmark"),
                        change("4", "Kitchen refit plan", "Text", "lucide:sticky-note", "core.note"),
                        change("5", "Sintra by train", "Text", "lucide:sticky-note", "core.note"),
                        change("6", "Passport", "Tag", "lucide:file", "core.file"),
                        change("7", "Pastel de nata", "New", "lucide:sticky-note", "core.note"),
                    ],
                    actions: [StatusAction(id: "again", title: Text(Words.tryAgain), perform: nothing)],
                    note: Text(Words.updated(.now)))
            }
            popover {
                StatusPopover(
                    title: Text(Words.cantConnect), detail: Text(Words.cantConnectDetail),
                    actions: [StatusAction(id: "again", title: Text(Words.tryAgain), perform: nothing)],
                    note: Text(Words.updated(.now)))
            }
            popover {
                StatusPopover(
                    title: Text(Words.gettingYourMarfa), detail: Text(Words.gettingYourMarfaDetail),
                    progress: CatchUpProgress(share: 0.26, say: Words.catchUp(1240, of: 4812)),
                    note: Text(Words.startedAt(.now)))
            }
            popover {
                StatusPopover(
                    title: Text(Words.changesNotTaken(2)),
                    detail: Text(Words.keptOnThisMac),
                    refusedHeading: Text(Words.changesNotAccepted(2)),
                    refused: [
                        RefusedChange(
                            id: "1", name: "Monstera on the landing",
                            reason: String(localized: Words.notAcceptedRequired("Species")),
                            icon: "lucide:sticky-note", family: .gold,
                            actions: [RefusedAction(id: "open", title: "Open Item")]),
                        RefusedChange(
                            id: "2", name: "Lisbon in May: what we decided",
                            reason: Words.changedElsewhere.string, icon: "lucide:sticky-note",
                            family: .gold),
                    ],
                    actions: [StatusAction(id: "again", title: Text(Words.sendAgain), perform: nothing)],
                    note: Text(Words.updated(.now)))
            }
        }
        .padding(Spacing.step24)
        .background(DesignColor.desk)
    }

    private func change(_ id: String, _ name: String, _ what: String, _ icon: String, _ type: String)
        -> WaitingChange
    {
        WaitingChange(id: id, name: name, change: what, icon: icon, family: .of(type: type))
    }

    private func popover(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .surface(DesignColor.panel, in: RoundedRectangle(cornerRadius: Radius.float), shadow: .float)
    }
}

#Preview("Light") {
    StatusPopoverGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    StatusPopoverGallery().preferredColorScheme(.dark)
}
#endif
