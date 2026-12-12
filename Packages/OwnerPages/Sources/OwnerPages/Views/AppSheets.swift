import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI

/// What an app keeps for itself: its counts by type, then its items, a page at a time.
struct AppDataSheet: View {
    let apps: AppsModel
    let grant: AppGrant
    @State private var vendor: String
    @Environment(\.dismiss) private var dismiss

    init(apps: AppsModel, grant: AppGrant) {
        self.apps = apps
        self.grant = grant
        _vendor = State(initialValue: grant.vendors.first ?? "")
    }

    var body: some View {
        SheetForm(Text(verbatim: Words.dataTitle(apps.appName(of: grant))), width: PartSize.wideDialog) {
            VStack(alignment: .leading, spacing: Spacing.step12) {
                if grant.vendors.count > 1 {
                    PopUp(Text(Words.appsGiveDataData.string), selection: $vendor) {
                        ForEach(grant.vendors, id: \.self) { Text(verbatim: $0).tag($0) }
                    }
                }
                if apps.dataVendor == vendor {
                    SurfaceGroup {
                        if apps.dataTypes.isEmpty {
                            SurfaceRow(Text(Words.appsDataNone.string))
                        }
                        ForEach(apps.dataTypes, id: \.type) { type in
                            SurfaceRow(
                                Text(
                                    verbatim: Words.dataTypeCount(
                                        type.type, Words.itemCount(type.active + type.archived + type.trashed))))
                        }
                    }
                    if !apps.dataItems.isEmpty {
                        ScrollView {
                            SurfaceGroup {
                                ForEach(apps.dataItems, id: \.id) { item in
                                    SurfaceRow(Text(verbatim: item.name), detail: Text(verbatim: item.type))
                                }
                            }
                        }
                        .scaledFrame(maxHeight: PartSize.dialogList)
                    }
                    if apps.dataNext != nil {
                        CommandButton(.plain, isSmall: true, minimumWidth: 0) {
                            Task { await apps.loadMoreData(of: vendor) }
                        } label: {
                            Text(Words.actionShowMore.string)
                        }
                    }
                } else if let problem = apps.problem {
                    RowDetail(Text(verbatim: problem.message(keepingDraft: false)), tone: .needsYou)
                } else {
                    LoadingSpinner(Text(Words.stateReading.string))
                }
            }
        } foot: {
            CommandButton(.main, action: { dismiss() }) { Text(Words.actionDone.string) }
                .keyboardShortcut(.defaultAction)
        }
        .task(id: vendor) { await apps.showData(of: vendor) }
    }
}

/// Gives the data an app keeps to another app the owner approved, such as the same app under a new identity.
struct GiveDataSheet: View {
    let apps: AppsModel
    let grant: AppGrant
    @State private var vendor: String
    @State private var target: String
    @Environment(\.dismiss) private var dismiss

    init(apps: AppsModel, grant: AppGrant) {
        self.apps = apps
        self.grant = grant
        _vendor = State(initialValue: grant.vendors.first ?? "")
        _target = State(initialValue: apps.otherApps(than: grant).first?.clientID ?? "")
    }

    var body: some View {
        let others = apps.otherApps(than: grant)
        SheetForm(
            Text(Words.appsGiveDataTitle.string),
            message: Text(verbatim: Words.giveDataMessage(apps.appName(of: grant)))
        ) {
            SurfaceGroup {
                if grant.vendors.count > 1 {
                    SurfaceRow(Text(Words.appsGiveDataData.string)) {
                        PopUp(Text(Words.appsGiveDataData.string), selection: $vendor) {
                            ForEach(grant.vendors, id: \.self) { Text(verbatim: $0).tag($0) }
                        }
                    }
                }
                SurfaceRow(Text(Words.appsGiveDataTo.string)) {
                    if others.isEmpty {
                        Text(Words.appsNoOtherApps.string)
                    } else {
                        PopUp(Text(Words.appsGiveDataTo.string), selection: $target) {
                            ForEach(others, id: \.clientID) { Text(verbatim: apps.appName(of: $0)).tag($0.clientID) }
                        }
                    }
                }
            }
        } foot: {
            CommandButton(.standard, action: { dismiss() }) { Text(Words.actionCancel.string) }
                .keyboardShortcut(.cancelAction)
            CommandButton(.main, action: give) { Text(Words.appsGiveData.string) }
                .keyboardShortcut(.defaultAction)
                .disabled(vendor.isEmpty || target.isEmpty)
                .ownerWriteControl(needs: .grantsManage)
        }
    }

    private func give() {
        let vendor = vendor
        let target = target
        dismiss()
        Task { await apps.give(vendor: vendor, of: grant, to: target) }
    }
}

/// Takes scopes away from an app: each scope it holds is a switch, and the owner turns off what it no longer needs.
struct AppLessAccessSheet: View {
    let apps: AppsModel
    let grant: AppGrant
    @State private var kept: Set<String>
    @Environment(\.dismiss) private var dismiss

    init(apps: AppsModel, grant: AppGrant) {
        self.apps = apps
        self.grant = grant
        _kept = State(initialValue: Set(grant.scopes))
    }

    /// Whether the switches take something away and leave the app something to hold.
    private var canNarrow: Bool { !kept.isEmpty && kept.count < grant.scopes.count }

    var body: some View {
        SheetForm(
            Text(Words.appsLessAccessTitle.string),
            message: Text(verbatim: Words.appsLessAccessMessage(apps.appName(of: grant))),
            width: PartSize.wideDialog
        ) {
            ScrollView {
                SurfaceGroup {
                    // The Marfa's own scope names, as the app asked for them.
                    ForEach(grant.scopes, id: \.self) { scope in
                        SurfaceRow(Text(verbatim: scope)) {
                            Toggle(
                                isOn: Binding(
                                    get: { kept.contains(scope) },
                                    set: { if $0 { kept.insert(scope) } else { kept.remove(scope) } })
                            ) { EmptyView() }
                            .labelsHidden()
                            .accessibilityLabel(Text(verbatim: scope))
                        }
                    }
                }
            }
            .scaledFrame(maxHeight: PartSize.dialogList)
        } foot: {
            CommandButton(.standard, action: { dismiss() }) { Text(Words.actionCancel.string) }
                .keyboardShortcut(.cancelAction)
            CommandButton(.main, action: narrow) { Text(Words.actionGiveLess.string) }
                .keyboardShortcut(canNarrow ? .defaultAction : nil)
                .disabled(!canNarrow)
                .ownerWriteControl(needs: .grantsManage)
        }
    }

    private func narrow() {
        guard canNarrow else { return }
        let scopes = grant.scopes.filter(kept.contains)
        dismiss()
        Task { await apps.narrow(grant, to: scopes) }
    }
}

/// Disconnects an app, and says what that removes: its sign-in always, its keys and its own data only when chosen.
struct DisconnectSheet: View {
    let apps: AppsModel
    let account: AccountModel
    let grant: AppGrant
    @State private var revokingKeys = false
    @State private var removingData = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let keys = account.keysMade(bySignIn: grant.id)
        let items = apps.itemCount(of: grant)
        let overCap = (items ?? 0) > AppsModel.disconnectDataCap
        let hasData = !grant.vendors.isEmpty && items != 0
        SheetForm(
            Text(verbatim: Words.disconnectTitle(apps.appName(of: grant))),
            message: Text(Words.appsDisconnectMessage.string)
        ) {
            SurfaceGroup {
                if apps.canRevokeKeys(of: grant) {
                    SurfaceRow(Text(Words.appsRevokeKeys.string), detail: keysDetail(keys)) {
                        Toggle(isOn: $revokingKeys) { EmptyView() }
                            .labelsHidden()
                            .accessibilityLabel(Text(Words.appsRevokeKeys.string))
                            .disabled(account.canManageSignIns && keys == 0)
                    }
                }
                SurfaceRow(Text(Words.appsDeleteOwnData.string), detail: dataDetail(items, hasData, overCap)) {
                    Toggle(isOn: $removingData) { EmptyView() }
                        .labelsHidden()
                        .accessibilityLabel(Text(Words.appsDeleteOwnData.string))
                        .disabled(!hasData || overCap)
                        .ownerWriteControl(needs: .itemsPurge)
                        .ownerWriteControl(needs: .schemaWrite)
                }
            }
        } foot: {
            CommandButton(.standard, action: { dismiss() }) { Text(Words.actionCancel.string) }
                .keyboardShortcut(.defaultAction)
            CommandButton(.standard, role: .destructive, action: disconnect) { Text(Words.appsDisconnect.string) }
                .ownerWriteControl(needs: .grantsManage)
        }
    }

    /// How many keys the app made, where the sign-ins say.
    private func keysDetail(_ keys: Int) -> Text? {
        guard account.canManageSignIns else { return nil }
        return switch keys {
        case 0: Text(Words.appsRevokeKeysNone.string)
        case 1: Text(Words.appsRevokeKeysOne.string)
        default: Text(verbatim: Words.revokeKeysDetail(keys))
        }
    }

    private func dataDetail(_ items: Int?, _ hasData: Bool, _ overCap: Bool) -> Text {
        if !hasData { return Text(Words.appsDataNone.string) }
        if overCap { return Text(Words.appsDeleteOwnDataOverCap.string) }
        let what = items.map(Words.itemCount) ?? grant.vendors.joined(separator: ", ")
        return Text(verbatim: Words.deleteOwnDataDetail(what))
    }

    private func disconnect() {
        let revokingKeys = revokingKeys && apps.canRevokeKeys(of: grant)
        let removingData = removingData
        dismiss()
        Task { await apps.disconnect(grant, revokingKeys: revokingKeys, removingData: removingData) }
    }
}
