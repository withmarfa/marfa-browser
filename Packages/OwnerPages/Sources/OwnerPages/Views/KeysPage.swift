import BrowserCore
import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI

/// The owner's keys: what each reaches, who made it, when it expires and when it was last used, with New Key and a menu
/// on each key to give it less access, change its expiry or revoke it.
struct KeysPage: View {
    let surface: OwnerSurface
    // periphery:ignore - The table writes the keyboard's selection here through its binding; the page never reads it.
    @State private var selection: String?
    @State private var creating = false
    @State private var sheet: KeySheet?
    @State private var revoking: APIKey?

    var body: some View {
        let keys = surface.models.keys
        OwnerPageView(
            surface: surface, page: .keys, width: .yourMarfaWide, hasContent: !keys.keys.isEmpty, load: keys.load,
            reload: reload
        ) {
            MarfaHead(
                Text(Words.sectionKeys.string),
                count: keys.keys.isEmpty ? nil : Text(verbatim: String(keys.keys.count))
            ) {
                CommandButton(.standard, isSmall: true) {
                    creating = true
                } label: {
                    HStack(spacing: Spacing.step6) {
                        SymbolIcon(.plus, size: IconSize.smallButton)
                        Text(Words.keysNewKey.string)
                    }
                }
                .disabled(!keys.canMake)
                .ownerWriteControl(needs: keys.writeNeeds)
            }
        } content: {
            if keys.keys.isEmpty {
                EmptyState(
                    Text(Words.keysEmpty.string), actionTitle: Text(Words.keysNewKey.string),
                    onAction: keys.canMake ? { @MainActor in creating = true } : nil)
            } else {
                table
            }
        }
        .sheet(isPresented: $creating) {
            NewKeySheet(keys: keys, types: surface.models.types.rows)
                .interactiveDismissDisabled()
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .lessAccess(let key): KeyLessAccessSheet(keys: keys, key: key)
            case .expiry(let key): KeyExpirySheet(keys: keys, key: key)
            }
        }
        .alert(
            Text(verbatim: Words.revokeTitle(revoking?.label ?? "")),
            isPresented: Binding(get: { revoking != nil }, set: { if !$0 { revoking = nil } }),
            presenting: revoking
        ) { key in
            Button(Words.actionCancel.string, role: .cancel) {}
                .keyboardShortcut(.defaultAction)
            Button(role: .destructive) {
                Task { await keys.revoke(key) }
            } label: {
                Text(Words.actionRevoke.string)
            }
        } message: { _ in
            Text(Words.keysRevokeMessage.string)
        }
    }

    private var table: some View {
        let keys = surface.models.keys
        return OwnerTable(
            nameTitle: Text(Words.columnLabel.string),
            columns: [
                OwnerColumn(Text(Words.columnAccess.string), width: ColumnWidth.reach, priority: 2),
                OwnerColumn(Text(Words.columnCreatedBy.string), width: ColumnWidth.shortValue, priority: 1),
                OwnerColumn(Text(Words.columnExpires.string), width: ColumnWidth.narrowValue, priority: 4),
                OwnerColumn(Text(Words.columnLastUsed.string), width: ColumnWidth.narrowValue, priority: 3),
            ],
            rows: keys.keys, selection: $selection, actionsWidth: PartSize.tableMore, showsActionsAlways: true,
            nameMinimum: PartSize.shortNameMinimum,
            title: { Text(verbatim: $0.label) },
            note: { keys.isOwn($0) ? Text(Words.signInsThisApp.string) : nil },
            detail: { key in
                guard keys.problemRow == key.id, let problem = keys.problem else { return nil }
                return Text(verbatim: problem.message(keepingDraft: false)).foregroundStyle(DesignColor.needsYou)
            },
            cell: { key, index in cell(key, column: index) },
            actions: { key in IconMenu { menu(for: key) } },
            menu: { key in menu(for: key) })
    }

    private func cell(_ key: APIKey, column: Int) -> OwnerCell {
        switch column {
        case 0: return OwnerCell(Text(verbatim: Self.access(of: key, typeTitle: typeTitle)))
        case 1: return OwnerCell(Text(verbatim: maker(of: key)))
        case 2:
            let expiry = Words.expiry(key.expiresAt)
            return OwnerCell(Text(verbatim: expiry.words), tone: expiry.isSoon ? .needsYou : .quiet)
        default: return OwnerCell(Text(verbatim: Words.lastUsed(key.lastUsedAt)))
        }
    }

    @ViewBuilder private func menu(for key: APIKey) -> some View {
        let keys = surface.models.keys
        // This app's own key is never revoked or narrowed from here, which would end the app's access.
        if !keys.isOwn(key) {
            Button(Words.actionGiveLessMenu.string) { sheet = .lessAccess(key) }
                .disabled(!keys.canChange(key))
                .ownerWriteControl(needs: keys.writeNeeds)
        }
        Button(Words.keysChangeExpiryMenu.string) { sheet = .expiry(key) }
            .disabled(!keys.canRevoke)
            .ownerWriteControl(needs: keys.writeNeeds)
        if !keys.isOwn(key) {
            Divider()
            Button(Words.actionRevokeMenu.string, role: .destructive) { revoking = key }
                .disabled(!keys.canChange(key))
                .ownerWriteControl(needs: keys.writeNeeds)
        }
    }

    /// The owner, or the app that made the key, by its name where the apps have been read.
    private func maker(of key: APIKey) -> String {
        let grants = surface.models.apps.grants
        return surface.models.keys.maker(of: key) { client in
            grants.first { $0.clientID == client }?.clientName
        } ?? Words.keysYou.string
    }

    private func typeTitle(_ id: String) -> String {
        surface.models.types.rows.first { $0.id == id }?.title ?? id
    }

    /// What a key reaches, in a few words: its items, then its owner tasks.
    static func access(of key: APIKey, typeTitle: (String) -> String) -> String {
        let reached = key.typePermissions.filter { $0.value != .none }
        let level = KeyNarrowing.most(reached)
        let items: String? =
            if reached["*"] != nil {
                Words.accessAll(Words.level(level))
            } else if let only = reached.first, reached.count == 1 {
                Words.accessType(typeTitle(only.key), Words.level(only.value))
            } else if reached.count > 1 {
                Words.accessTypes(reached.count, Words.level(level))
            } else {
                nil
            }
        let tasks: String? =
            switch key.permissions.count {
            case 0: nil
            case 1: Words.keysTaskOne.string
            default: Words.accessTasks(key.permissions.count)
            }
        switch (items, tasks) {
        case (let items?, let tasks?): return Words.accessWithTasks(items, tasks)
        case (let items?, nil): return items
        case (nil, let tasks?): return tasks
        case (nil, nil): return Words.accessNone.string
        }
    }

    /// Reads the keys, the apps that made some of them, and the types a key's access names.
    private func reload() async {
        await surface.models.keys.reload()
        await surface.models.apps.reload()
        await surface.models.types.reload()
    }
}

/// The sheet the Keys page shows, for one key.
private enum KeySheet: Identifiable {
    case lessAccess(APIKey)
    case expiry(APIKey)

    var id: String {
        switch self {
        case .lessAccess(let key): "less-" + key.id
        case .expiry(let key): "expiry-" + key.id
        }
    }
}
