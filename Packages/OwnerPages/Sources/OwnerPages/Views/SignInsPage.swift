import BrowserCore
import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI

/// The browsers, apps and keys that can reach the Marfa, by kind, with Rename and End on each and End All on each kind.
struct SignInsPage: View {
    let surface: OwnerSurface
    // periphery:ignore - The table writes the keyboard's selection here through its binding; the page never reads it.
    @State private var selection: String?
    @State private var ending: SignIn?
    @State private var endingAll: SignInGroup?

    var body: some View {
        let account = surface.models.account
        OwnerPageView(
            surface: surface, page: .browsers, hasContent: !account.signIns.isEmpty,
            load: account.load, reload: account.reload
        ) {
            MarfaHead(
                Text(Words.sectionSignIns.string),
                count: account.signInsRead ? Text(verbatim: String(account.signIns.count)) : nil,
                lead: Text(Words.signInsLead.string)
            ) { EmptyView() }
        } content: {
            content
        }
        .renameSheet(account)
        .alert(
            Text(verbatim: Words.endTitle(ending?.name ?? "")),
            isPresented: Binding(get: { ending != nil }, set: { if !$0 { ending = nil } }),
            presenting: ending
        ) { signIn in
            endButtons(for: signIn)
        } message: { signIn in
            Text(verbatim: Self.endMessage(for: signIn, keysMade: account.keysMade(by: signIn)))
        }
        .dialogPreventsAppTermination(false)
        .alert(
            Text((endingAll?.endAllTitle ?? .signInsEndAll).string),
            isPresented: Binding(get: { endingAll != nil }, set: { if !$0 { endingAll = nil } }),
            presenting: endingAll
        ) { group in
            endAllButtons(for: group)
        } message: { group in
            Text(verbatim: endAllMessage(for: group))
        }
        .dialogPreventsAppTermination(false)
    }

    @ViewBuilder private var content: some View {
        let account = surface.models.account
        if account.signIns.isEmpty {
            EmptyState(
                Text(verbatim: account.signInsFailure?.message(keepingDraft: false) ?? Words.signInsEmpty.string))
        } else {
            if account.problemRow == nil, let problem = account.problem {
                RowDetail(Text(verbatim: problem.message(keepingDraft: false)), tone: .needsYou)
                    .padding(.horizontal, Spacing.textEdge)
            }
            ForEach(SignInGroup.groups(of: account.signIns)) { group in
                section(group)
            }
        }
    }

    // MARK: A kind of sign-in

    private func section(_ group: SignInGroup) -> some View {
        let account = surface.models.account
        let canEndAll = group.kinds.allSatisfy { account.canEndAll(of: $0) }
        let anyToEnd = group.rows.contains { account.canEnd($0) }
        return SurfaceSection(
            Text(group.title.string), count: Text(verbatim: String(group.rows.count)), grouped: false
        ) {
            OwnerTable(
                nameTitle: Text(Words.columnName.string),
                columns: [
                    OwnerColumn(Text(Words.columnLastUsed.string), width: ColumnWidth.lastUsed, priority: 3),
                    OwnerColumn(Text(Words.columnSince.string), width: ColumnWidth.narrowValue, priority: 1),
                    OwnerColumn(Text(Words.columnExpires.string), width: ColumnWidth.expires, priority: 2),
                ],
                rows: group.rows, selection: $selection, actionRoom: .reserved(PartSize.tableTwoActions),
                nameMinimum: PartSize.shortNameMinimum,
                title: { Text(verbatim: $0.name) },
                note: { account.isOwn($0) ? Text(Words.signInsThisApp.string) : nil },
                detail: { signIn in
                    guard account.problemRow == signIn.id, let problem = account.problem else { return nil }
                    return Text(verbatim: problem.message(keepingDraft: false)).foregroundStyle(DesignColor.needsYou)
                },
                cell: { signIn, index in Self.cell(signIn, column: index) },
                actions: { signIn in actions(for: signIn) },
                menu: { signIn in menu(for: signIn) })
        } accessory: {
            Button(group.endAll.string) { endingAll = group }
                .disabled(!canEndAll || !anyToEnd)
                .help(canEndAll ? "" : Words.signInsCantTellOwn.string)
                .ownerWriteControl(needs: .signInsManage)
        }
    }

    static func cell(_ signIn: SignIn, column: Int, now: Date = .now) -> OwnerCell {
        switch column {
        case 0: return OwnerCell(Text(verbatim: Words.lastUsed(signIn.lastUsedAt, now: now)))
        case 1: return OwnerCell(Text(verbatim: Words.shortDay(signIn.createdAt, now: now)))
        default:
            let expiry = Words.expiry(signIn.expiresAt, now: now)
            return OwnerCell(Text(verbatim: expiry.words), tone: expiry.isSoon ? .needsYou : .quiet)
        }
    }

    @ViewBuilder private func actions(for signIn: SignIn) -> some View {
        let account = surface.models.account
        if AccountModel.canRename(signIn) {
            CommandButton(isSmall: true, minimumWidth: 0) {
                account.startRenaming(signIn)
            } label: {
                Text(Words.actionRename.string)
            }
            .ownerWriteControl(needs: .signInsManage)
        }
        if account.canEnd(signIn) {
            CommandButton(.standard, role: .destructive, isSmall: true, minimumWidth: 0) {
                ending = signIn
            } label: {
                Text(Words.actionEnd.string)
            }
            .ownerWriteControl(needs: .signInsManage)
        }
    }

    @ViewBuilder private func menu(for signIn: SignIn) -> some View {
        let account = surface.models.account
        if AccountModel.canRename(signIn) {
            Button(Words.actionRenameMenu.string) { account.startRenaming(signIn) }
                .ownerWriteControl(needs: .signInsManage)
        }
        if account.canEnd(signIn) {
            Button(Words.actionEndMenu.string, role: .destructive) { ending = signIn }
                .ownerWriteControl(needs: .signInsManage)
        }
    }

    // MARK: Ending

    @ViewBuilder private func endButtons(for signIn: SignIn) -> some View {
        let account = surface.models.account
        Button(Words.actionCancel.string, role: .cancel) {}
            .keyboardShortcut(.defaultAction)
        Button(role: .destructive) {
            Task { await account.end(signIn, revokingKeys: false) }
        } label: {
            Text(Words.actionEnd.string)
        }
        if account.keysMade(by: signIn) > 0, account.canRevokeKeys(of: signIn) {
            Button(role: .destructive) {
                Task { await account.end(signIn, revokingKeys: true) }
            } label: {
                Text(Words.signInsEndAndRevoke.string)
            }
        }
    }

    /// What ending `signIn` stops, and what stays: anything it added, and the keys it made unless they are revoked too.
    static func endMessage(for signIn: SignIn, keysMade: Int) -> String {
        let ends: Words =
            switch signIn.kind {
            case .browser: .signInsEndBrowserMessage
            case .app: .signInsEndAppMessage
            case .key: .signInsEndKeyMessage
            case .other: .signInsEndOtherMessage
            }
        switch keysMade {
        case 0: return ends.string
        case 1: return ends.string + " " + Words.signInsKeyMadeOne.string
        default: return ends.string + " " + Words.keysMade(keysMade)
        }
    }

    @ViewBuilder private func endAllButtons(for group: SignInGroup) -> some View {
        let account = surface.models.account
        Button(Words.actionCancel.string, role: .cancel) {}
            .keyboardShortcut(.defaultAction)
        Button(role: .destructive) {
            Task { await endAll(group, revokingKeys: false) }
        } label: {
            Text(Words.signInsEndAll.string)
        }
        if group.rows.contains(where: { account.canEnd($0) && account.keysMade(by: $0) > 0 }),
            group.kinds.allSatisfy({ account.canRevokeKeys(ofAll: $0) })
        {
            Button(role: .destructive) {
                Task { await endAll(group, revokingKeys: true) }
            } label: {
                Text(Words.signInsEndAllAndRevoke.string)
            }
        }
    }

    private func endAll(_ group: SignInGroup, revokingKeys: Bool) async {
        for kind in group.kinds {
            await surface.models.account.endAll(of: kind, revokingKeys: revokingKeys)
        }
    }

    private func endAllMessage(for group: SignInGroup) -> String {
        let account = surface.models.account
        let keepsOwn = group.kinds.contains(account.ownSignInKind)
        return switch group.id {
        case .browsers: Words.signInsEndAllBrowsersMessage.string
        case .apps: (keepsOwn ? Words.signInsEndAllAppsButOwnMessage : .signInsEndAllAppsMessage).string
        case .keys: (keepsOwn ? Words.signInsEndAllKeysButOwnMessage : .signInsEndAllKeysMessage).string
        case .others: Words.signInsEndAllOthersMessage.string
        }
    }
}

/// The sign-ins of one kind, as the page groups them; every kind this build does not know is grouped as Others.
struct SignInGroup: Identifiable {
    enum Family: Hashable, CaseIterable {
        case browsers, apps, keys, others
    }

    let id: Family
    let rows: [SignIn]

    /// The kinds the group holds, each of which End All ends.
    var kinds: [SignInKind] {
        switch id {
        case .browsers: [.browser]
        case .apps: [.app]
        case .keys: [.key]
        case .others:
            rows.reduce(into: [SignInKind]()) { kinds, row in
                if !kinds.contains(row.kind) { kinds.append(row.kind) }
            }
        }
    }

    var title: Words {
        switch id {
        case .browsers: .signInsBrowsers
        case .apps: .signInsApps
        case .keys: .signInsKeys
        case .others: .signInsOthers
        }
    }

    var endAll: Words {
        switch id {
        case .browsers: .signInsEndAllBrowsers
        case .apps: .signInsEndAllApps
        case .keys: .signInsEndAllKeys
        case .others: .signInsEndAllOthers
        }
    }

    var endAllTitle: Words {
        switch id {
        case .browsers: .signInsEndAllBrowsersTitle
        case .apps: .signInsEndAllAppsTitle
        case .keys: .signInsEndAllKeysTitle
        case .others: .signInsEndAllOthersTitle
        }
    }

    /// The groups that hold any sign-in, browsers first.
    static func groups(of signIns: [SignIn]) -> [SignInGroup] {
        Family.allCases.compactMap { family in
            let rows = signIns.filter { family == Self.family(of: $0.kind) }
            return rows.isEmpty ? nil : SignInGroup(id: family, rows: rows)
        }
    }

    static func family(of kind: SignInKind) -> Family {
        switch kind {
        case .browser: .browsers
        case .app: .apps
        case .key: .keys
        case .other: .others
        }
    }
}
