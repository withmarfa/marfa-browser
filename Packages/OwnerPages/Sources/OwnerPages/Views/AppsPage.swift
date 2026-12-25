import BrowserCore
import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI

/// The apps the owner approved: what each can reach, the data it keeps, and a menu to look at, give away or delete that
/// data, give it less access or disconnect it.
struct AppsPage: View {
    let surface: OwnerSurface
    // periphery:ignore - The table writes the keyboard's selection here through its binding; the page never reads it.
    @State private var selection: String?
    @State private var sheet: AppSheet?
    @State private var deleting: AppGrant?

    var body: some View {
        let apps = surface.models.apps
        OwnerPageView(
            surface: surface, page: .apps, hasContent: !apps.grants.isEmpty,
            load: apps.load, reload: reload
        ) {
            MarfaHead(
                Text(Words.sectionApps.string),
                count: apps.load == .loaded ? Text(verbatim: String(apps.grants.count)) : nil,
                lead: Text(Words.appsLead.string)
            ) { EmptyView() }
        } content: {
            if apps.grants.isEmpty {
                EmptyState(Text(Words.appsEmpty.string), detail: Text(Words.appsEmptyDetail.string))
            } else {
                table
            }
        }
        .sheet(item: $sheet) { sheet in
            Group {
                switch sheet {
                case .data(let grant): AppDataSheet(apps: apps, grant: grant)
                case .give(let grant): GiveDataSheet(apps: apps, grant: grant)
                case .lessAccess(let grant): AppLessAccessSheet(apps: apps, grant: grant)
                case .disconnect(let grant):
                    DisconnectSheet(apps: apps, account: surface.models.account, grant: grant)
                }
            }
            .presentationPreventsAppTermination(false)
        }
        .alert(
            Text(verbatim: Words.deleteDataTitle(deleting.map(apps.appName(of:)) ?? "")),
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { grant in
            Button(Words.actionCancel.string, role: .cancel) {}
                .keyboardShortcut(.defaultAction)
            Button(role: .destructive) {
                Task { await apps.removeData(of: grant) }
            } label: {
                Text(Words.appsDeletePermanently.string)
            }
        } message: { _ in
            Text(Words.appsDeleteDataMessage.string)
        }
        .dialogPreventsAppTermination(false)
    }

    private var table: some View {
        let apps = surface.models.apps
        return SurfaceSection(caption: Text(Words.appsCaption.string), grouped: false) {
            OwnerTable(
                nameTitle: Text(Words.columnApp.string),
                columns: [
                    OwnerColumn(Text(Words.columnKind.string), width: ColumnWidth.narrowValue, priority: 2),
                    OwnerColumn(Text(Words.columnItems.string), width: ColumnWidth.access, priority: 4),
                    OwnerColumn(Text(Words.columnSettings.string), width: ColumnWidth.access, priority: 3),
                    OwnerColumn(Text(Words.columnOwnData.string), width: ColumnWidth.ownData, priority: 1),
                    OwnerColumn(Text(Words.columnLastUsed.string), width: ColumnWidth.lastUsed, priority: 5),
                ],
                rows: apps.grants, selection: $selection, actionRoom: .reserved(PartSize.tableMore),
                showsActionsAlways: true,
                nameMinimum: PartSize.shortNameMinimum,
                title: { Text(verbatim: apps.appName(of: $0)) },
                note: { apps.isOwn($0) ? Text(Words.signInsThisApp.string) : nil },
                detail: { detail(of: $0) },
                cell: { grant, index in cell(grant, column: index) },
                actions: { grant in
                    IconMenu { menu(for: grant) }
                },
                menu: { grant in menu(for: grant) })
        } accessory: {
            EmptyView()
        }
    }

    /// When the app was approved, then what the last change to it said: a refusal, or what a deletion left.
    private func detail(of grant: AppGrant) -> Text {
        let apps = surface.models.apps
        let approved = Text(verbatim: Words.approved(Words.shortDay(grant.grantedAt)))
        if apps.problemRow == grant.id, let problem = apps.problem {
            let why = Text(verbatim: problem.message(keepingDraft: false)).foregroundStyle(DesignColor.needsYou)
            return Text("\(approved)\n\(why)")
        }
        if apps.removalRow == grant.id, let removal = apps.removal {
            let removed =
                removal.remainingItems > 0
                ? Words.removedLeft(removal.removedItems, removal.remainingItems)
                : Words.removed(items: removal.removedItems)
            return Text("\(approved)\n\(Text(verbatim: removed))")
        }
        return approved
    }

    private func cell(_ grant: AppGrant, column: Int) -> OwnerCell {
        let apps = surface.models.apps
        switch column {
        case 0: return OwnerCell(Text(Self.kind(grant.kind)))
        case 1: return OwnerCell(Text(verbatim: Words.level(grant.itemAccess)))
        case 2: return OwnerCell(Text((grant.changesSettings ? Words.accessFull : .accessNone).string))
        case 3:
            guard !grant.vendors.isEmpty, let count = apps.itemCount(of: grant), count > 0 else {
                return OwnerCell(Text(Words.appsNoOwnData.string))
            }
            return OwnerCell(
                Text(verbatim: Words.itemCount(count)),
                detail: Text(verbatim: grant.vendors.joined(separator: ", ")))
        default: return OwnerCell(Text(verbatim: Words.lastUsed(grant.lastUsedAt)))
        }
    }

    static func kind(_ kind: AppGrantKind) -> String {
        switch kind {
        case .app: Words.appsKindApp.string
        case .web: Words.appsKindWeb.string
        case .cli: Words.appsKindCommandLine.string
        case .other(let name): name
        }
    }

    @ViewBuilder private func menu(for grant: AppGrant) -> some View {
        let apps = surface.models.apps
        let hasData = !grant.vendors.isEmpty
        Button(Words.appsShowData.string) { sheet = .data(grant) }
            .disabled(!hasData)
            .ownerWriteControl(needs: .grantsManage)
        Button(Words.appsGiveDataMenu.string) { sheet = .give(grant) }
            .disabled(!hasData || apps.otherApps(than: grant).isEmpty)
            .ownerWriteControl(needs: .grantsManage)
        Button(Words.appsDeleteDataMenu.string, role: .destructive) { deleting = grant }
            .disabled(!hasData)
            .ownerWriteControl(needs: .grantsManage)
            .ownerWriteControl(needs: .itemsPurge)
            .ownerWriteControl(needs: .schemaWrite)
        if !apps.isOwn(grant) {
            Divider()
            if !apps.madeOwnKey(grant) {
                Button(Words.actionGiveLessMenu.string) { sheet = .lessAccess(grant) }
                    .disabled(grant.scopes.count < 2)
                    .ownerWriteControl(needs: .grantsManage)
            }
            Button(Words.appsDisconnectMenu.string) { sheet = .disconnect(grant) }
                .ownerWriteControl(needs: .grantsManage)
        }
    }

    /// Reads the apps, and the sign-ins where it may, which say how many keys each app made.
    private func reload() async {
        await surface.models.apps.reload()
        await surface.models.account.reload()
    }
}

/// The sheet the Apps page shows, for one app.
private enum AppSheet: Identifiable {
    case data(AppGrant)
    case give(AppGrant)
    case lessAccess(AppGrant)
    case disconnect(AppGrant)

    var id: String {
        switch self {
        case .data(let grant): "data-" + grant.id
        case .give(let grant): "give-" + grant.id
        case .lessAccess(let grant): "less-" + grant.id
        case .disconnect(let grant): "disconnect-" + grant.id
        }
    }
}
