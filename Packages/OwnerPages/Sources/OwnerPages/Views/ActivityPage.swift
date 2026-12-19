import BrowserCore
import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI

/// The audit log: who changed what in the Marfa and when, filtered by kind and by words, a page at a time.
struct ActivityPage: View {
    let surface: OwnerSurface
    /// The words typed in the search field, which are sent to the Marfa after a short pause.
    @State private var query = ""
    @State private var find = PageFind()
    @Environment(\.findTarget) private var findTarget
    @State private var kind = Self.allKinds
    // periphery:ignore - the table reads and writes it through $selection, which Periphery does not follow
    @State private var selection: String?

    /// The chip that shows every kind.
    private static let allKinds = "all"

    var body: some View {
        let log = surface.models.auditLog
        OwnerPageView(
            surface: surface, page: .activity, hasContent: !log.entries.isEmpty,
            load: log.load, reload: { await log.reload() }
        ) {
            head
        } content: {
            chips
            if log.load == .loaded, log.entries.isEmpty, log.next == nil {
                EmptyState(
                    Text(Words.activityEmpty.string),
                    actionTitle: Text(Words.activityShowAll.string),
                    actionSymbol: nil
                ) {
                    kind = Self.allKinds
                    query = ""
                }
            } else {
                table
            }
            footer
        }
        .task(id: query) { await applyQuery(log) }
        .onChange(of: kind) { _, chosen in
            log.filter.kind = AuditFilter.Kind(rawValue: chosen)
            Task { await log.reload() }
        }
        .onAppear { findTarget?.show(find) }
        .onDisappear { findTarget?.remove(find) }
    }

    private var head: some View {
        MarfaHead(Text(Words.sectionActivity.string)) {
            PageSearchField(text: $query, prompt: Words.activitySearch.string, focusRequests: find.requests)
                .scaledFrame(width: ControlWidth.text)
        }
    }

    private var chips: some View {
        let kinds: [Chip] =
            [Chip(id: Self.allKinds, title: Text(Words.activityAll.string))]
            + AuditFilter.Kind.allCases.map { Chip(id: $0.rawValue, title: Text(Self.title(of: $0))) }
        return Chips(kinds, selection: $kind)
    }

    private var table: some View {
        let log = surface.models.auditLog
        return VStack(alignment: .leading, spacing: 0) {
            OwnerTable(
                nameTitle: Text(Words.activityColumnWhat.string),
                columns: [
                    OwnerColumn(Text(Words.activityColumnWhen.string), width: 150, priority: 3, kind: .numeric),
                    OwnerColumn(Text(Words.activityColumnWho.string), width: 170, priority: 2),
                    OwnerColumn(Text(Words.activityColumnAction.string), width: 170, priority: 1),
                ],
                rows: log.entries,
                selection: $selection,
                title: { Text(verbatim: Self.what($0, in: log)) },
                cell: { entry, index in
                    switch index {
                    case 0: Text(verbatim: OwnerTime.tableWhen(entry.createdAt))
                    case 1: Text(verbatim: Self.who(entry))
                    default: Text(verbatim: Self.verb(of: entry.action))
                    }
                },
                actions: { _ in EmptyView() })
            // Reading the next page is asked for when the list reaches this line, never before.
            if log.next != nil {
                Color.clear
                    .frame(height: Spacing.hairline)
                    .onAppear { Task { await log.loadMore() } }
            }
            if let problem = log.problem {
                Text(verbatim: problem.message(keepingDraft: false))
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.needsYou)
                    .padding(.horizontal, Spacing.textEdge)
            }
        }
    }

    private var footer: some View {
        let days = surface.models.settings.entry("audit_retention_days")?.value.integer
        return Text(
            verbatim: days.map { Words.activityKept(Int($0)) + " " + Words.activityReadingNotRecorded.string }
                ?? Words.activityReadingNotRecorded.string
        )
        .textStyle(.callout)
        .foregroundStyle(DesignColor.textSecondary)
        .padding(.horizontal, Spacing.textEdge)
    }

    /// Sends the words typed, once they have stopped for a moment, and reads the first page again for them.
    private func applyQuery(_ log: AuditLogModel) async {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let sent = words.isEmpty ? nil : words
        guard sent != log.filter.text else { return }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        log.filter.text = sent
        await log.reload()
    }

    static func title(of kind: AuditFilter.Kind) -> String {
        switch kind {
        case .access: Words.activityKindAccess.string
        case .data: Words.activityKindData.string
        case .settings: Words.activityKindSettings.string
        case .housekeeping: Words.activityKindHousekeeping.string
        }
    }

    /// The thing the change was made to: an item by its title, once read, and anything else by its kind and identifier.
    static func what(_ entry: AuditEntry, in log: AuditLogModel) -> String {
        guard entry.resourceType == "item", let id = entry.resourceID else {
            return ([Self.words(entry.resourceType)] + [entry.resourceID].compactMap { $0 }).joined(separator: " ")
        }
        if let title = log.itemTitles[id] { return title.isEmpty ? Words.activityItemUntitled.string : title }
        return (log.goneItems.contains(id) ? Words.activityItemNotHeld : Words.activityItem).string
    }

    /// What was done, as a plain verb, such as Created for `item.create`.
    ///
    /// An action the app has no words for is written out from its name, as `connector.rewrite_request` is
    /// "Connector rewrite request".
    static func verb(of action: String) -> String {
        let word: Words? =
            switch action {
            case "item.update": .activityEdited
            case "item.tag": .activityTagged
            case "item.untag": .activityUntagged
            case "item.tags.replace": .activityRetagged
            case "item.transition": .activityMoved
            case "item.delete", "items.trash", "items.trash_named": .activityMovedToBin
            case "item.restore": .activityRestored
            case "item.purge", "items.trash_purged": .activityDeletedForGood
            case "export.run": .activityExported
            case "blob.upload": .activityUploaded
            case "restore_archive": .activityRestoredArchive
            case "owner.claimed": .activityClaimed
            default:
                switch action.split(separator: ".").last {
                case "create": .activityCreated
                case "update", "replace", "set", "mapping_change": .activityChanged
                case "delete", "retire": .activityDeleted
                case "register": .activityAdded
                case "clear": .activityRemoved
                case "revoke": .activityRevoked
                default: nil
                }
            }
        return word?.string ?? words(action)
    }

    /// A name such as `connector.rewrite_request` as words: "Connector rewrite request".
    private static func words(_ name: String) -> String {
        let spaced = name.replacing(/[._]/, with: " ")
        return spaced.prefix(1).uppercased() + spaced.dropFirst()
    }

    /// The sign-in that made the change, or Marfa itself.
    static func who(_ entry: AuditEntry) -> String {
        switch entry.actor {
        case .signIn(_, _, let name): name
        case .server: Words.activityServer.string
        case nil: ""
        }
    }
}
