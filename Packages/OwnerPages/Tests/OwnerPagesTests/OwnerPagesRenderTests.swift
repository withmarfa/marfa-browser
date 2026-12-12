import AppKit
import BrowserCore
import BrowserDesign
import Foundation
import Marfa
import MarfaAPI
import MarfaTypes
import Observation
import SwiftUI
import TestSupport
import Testing

@testable import OwnerPages

private let renderInstanceID = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"

private let renderOverview =
    "{\"instance\":{\"name\":\"Mine\",\"version\":\"0.0.133\"},\"credential\":{\"kind\":\"owner\",\"permissions\":[\"instance.read\"]},\"total\":3}"

private let renderAttention =
    "{\"data\":[{\"kind\":\"backup\",\"reference\":\"backup-run\",\"title\":\"The last backup failed\","
    + "\"description\":\"The backup folder did not answer on 11 Dec.\"}]}"

private let renderUpdate =
    "{\"release\":\"0.0.133\",\"check_enabled\":true,\"checked_at\":\"2026-12-12T09:16:00Z\",\"check_error\":null,"
    + "\"latest\":{\"release\":\"0.0.134\",\"published_at\":\"2026-12-10T10:00:00Z\"},\"available\":true,"
    + "\"method\":\"automatic\",\"step\":null,\"progress\":{\"state\":\"idle\",\"release\":null},\"last\":null}"

private let renderMetrics =
    "{\"items\":{\"total\":1284,\"by_state\":{\"active\":1200,\"trash\":84}},"
    + "\"types\":{\"core\":4,\"registered\":9,\"plugin\":2},\"keys\":{\"total\":3},\"webhooks\":{\"total\":2},"
    + "\"uptime_seconds\":864000,"
    + "\"process\":{\"version\":\"0.0.133\",\"memory_rss_bytes\":183500000,\"memory_rss_peak_bytes\":220000000,"
    + "\"cpu_user_seconds\":412.5,\"cpu_system_seconds\":38.2},"
    + "\"blobs\":{\"count\":642,\"total_bytes\":3221225472,\"by_kind\":{"
    + "\"image\":{\"count\":510,\"total_bytes\":1610612736},\"pdf\":{\"count\":88,\"total_bytes\":805306368},"
    + "\"audio_video\":{\"count\":30,\"total_bytes\":644245094},\"other\":{\"count\":14,\"total_bytes\":161061273}}},"
    + "\"storage\":{\"database_bytes\":96468992,\"wal_bytes\":4194304,"
    + "\"blob_volume_free_bytes\":214748364800,\"blob_volume_size_bytes\":500107862016,"
    + "\"rows\":{\"items\":1284,\"versions\":5210,\"event_log\":9120,\"audit_log\":400}}}"

private let renderHealth =
    "{\"status\":\"ok\",\"claimed\":true,\"version\":\"0.0.133\","
    + "\"components\":{\"database\":{\"status\":\"ok\",\"latency_ms\":2},"
    + "\"database_write\":{\"status\":\"ok\",\"latency_ms\":4},\"disk\":{\"status\":\"ok\"},"
    + "\"blob_storage\":{\"status\":\"ok\"}},"
    + "\"backups\":{\"status\":\"ok\",\"reason\":null,\"destination\":\"Backup folder\","
    + "\"last_backup\":\"backup-2026-12-12\",\"last_backup_at\":\"2026-12-12T03:00:00Z\",\"failures\":0}}"

private let renderBackups =
    "{\"data\":[{\"name\":\"backup-2026-12-12\",\"instance_id\":\"\(renderInstanceID)\","
    + "\"created_at\":\"2026-12-12T03:00:00Z\",\"size_bytes\":52428800}]}"

private let renderStores =
    "{\"data\":[{\"id\":\"s1\",\"kind\":\"disk\",\"locator\":\"/Volumes/Marfa Files\","
    + "\"attached_at\":\"2026-11-01T10:00:00Z\",\"detached_at\":null,\"error\":null}],\"min_copies\":2}"

private let renderOrphans =
    "{\"data\":[{\"hash\":\"ab12cd\",\"mime_type\":\"image/jpeg\",\"size_bytes\":2048000,"
    + "\"reported_at\":\"2026-12-11T20:00:00Z\"}]}"

private let renderProfile = #"{"name":"Ada Lovelace","username":"ada","email":"ada@example.com","avatar":null}"#

private let renderPasskeys =
    #"{"data":[{"id":"p-1","name":"MacBook Pro Touch ID","created_at":"2026-10-03T10:00:00Z","last_used_at":"2026-12-11T09:12:00Z"},"#
    + #"{"id":"p-2","name":null,"created_at":"2026-11-20T10:00:00Z","last_used_at":null}]}"#

private func renderSignIn(_ id: String, _ kind: String, _ name: String, mintedBy: String? = nil) -> String {
    let minted = mintedBy.map { "\"\($0)\"" } ?? "null"
    return "{\"id\":\"\(id)\",\"kind\":\"\(kind)\",\"name\":\"\(name)\",\"created_at\":\"2026-11-02T10:00:00Z\","
        + "\"last_used_at\":\"2026-12-11T21:31:00Z\",\"expires_at\":\"2027-03-02T10:00:00Z\",\"minted_by\":\(minted)}"
}

private let renderSignIns =
    "{\"data\":["
    + [
        renderSignIn("b-1", "browser", "Safari on MacBook Pro"), renderSignIn("b-2", "browser", "Firefox on Linux"),
        renderSignIn("g-1", "app", "Claude"), renderSignIn("k-own", "key", "Marfa Browser"),
        renderSignIn("k-2", "key", "Backup script", mintedBy: "g-1"),
    ].joined(separator: ",") + "]}"

private func renderKey(_ id: String, _ label: String, client: String?, types: String, held: String) -> String {
    let client = client.map { "\"\($0)\"" } ?? "null"
    return "{\"id\":\"\(id)\",\"label\":\"\(label)\",\"source\":\"\(id)\",\"sources\":[\"\(id)\"],"
        + "\"permissions\":[\(held)],\"oauth_client_id\":\(client),\"default_tier\":\"library\","
        + "\"type_permissions\":\(types),\"extension_permissions\":{},\"edge_permissions\":{\"*\":\"read\"},"
        + "\"metadata_permissions\":\(types),\"profile_permissions\":{},\"enforcement_override\":null,"
        + "\"created_at\":\"2026-11-02T10:00:00Z\",\"expires_at\":\"2027-02-01T10:00:00Z\","
        + "\"last_used_at\":\"2026-12-11T09:12:00Z\"}"
}

private let renderOwnKey = renderKey(
    "k-own", "Marfa Browser", client: nil, types: "{\"*\":\"write\"}", held: "\"instance.read\",\"keys.manage\"")

private let renderKeys =
    "{\"data\":["
    + [
        renderOwnKey,
        renderKey(
            "k-2", "Backup script", client: "client-9", types: "{\"user.note\":\"read\"}",
            held: "\"backups.manage\""),
        renderKey(
            "k-3", "Reading list", client: nil, types: "{\"user.bookmark\":\"read\",\"user.note\":\"read\"}", held: ""),
    ].joined(separator: ",") + "]}"

private let renderGrants =
    #"{"data":[{"id":"g-1","kind":"app","client_id":"client-9","client_name":"Claude","origins":[],"#
    + #""scopes":["items:read","items:write","settings:read"],"vendors":["app.claude"],"status":"active","#
    + #""granted_at":"2026-11-02T10:00:00Z","last_used_at":"2026-12-11T21:31:00Z"},"#
    + #"{"id":"g-2","kind":"cli","client_id":"marfa-cli","client_name":"Marfa command line","origins":[],"#
    + #""scopes":["items:read"],"vendors":[],"status":"active","#
    + #""granted_at":"2026-10-01T10:00:00Z","last_used_at":null}]}"#

private let renderAppData =
    #"{"vendor":"app.claude","client_id":"client-9","types":[{"type":"app.claude.memory","active":6,"archived":0,"trashed":0}],"#
    + #""data":[],"next_cursor":null}"#

private let renderJobs =
    "{\"data\":["
    + "{\"name\":\"trash-purge\",\"interval_seconds\":3600,\"next_run_at\":\"2026-12-12T10:00:00Z\",\"running_since\":\"2026-12-12T09:00:00Z\",\"last_started_at\":\"2026-12-12T09:00:00Z\",\"last_finished_at\":null,\"last_outcome\":null,\"last_error\":null,\"last_result\":null},"
    + "{\"name\":\"backup\",\"interval_seconds\":86400,\"next_run_at\":\"2026-12-13T03:00:00Z\",\"running_since\":null,\"last_started_at\":\"2026-12-11T03:00:00Z\",\"last_finished_at\":\"2026-12-11T03:02:00Z\",\"last_outcome\":\"failed\",\"last_error\":\"The backup folder did not answer.\",\"last_result\":null},"
    + "{\"name\":\"heartbeat\",\"interval_seconds\":60,\"next_run_at\":\"2026-12-12T09:31:00Z\",\"running_since\":null,\"last_started_at\":\"2026-12-12T09:30:00Z\",\"last_finished_at\":\"2026-12-12T09:30:00Z\",\"last_outcome\":\"held\",\"last_error\":null,\"last_result\":null},"
    + "{\"name\":\"feed-expiry\",\"interval_seconds\":3600,\"next_run_at\":\"2026-12-12T10:00:00Z\",\"running_since\":null,\"last_started_at\":\"2026-12-12T09:00:00Z\",\"last_finished_at\":\"2026-12-12T09:00:01Z\",\"last_outcome\":\"succeeded\",\"last_error\":null,\"last_result\":null},"
    + "{\"name\":\"version-thinning\",\"interval_seconds\":86400,\"next_run_at\":\"2026-12-13T04:00:00Z\",\"running_since\":null,\"last_started_at\":null,\"last_finished_at\":null,\"last_outcome\":null,\"last_error\":null,\"last_result\":null}"
    + "]}"

private let renderAudit =
    "{\"data\":["
    + "{\"id\":\"e1\",\"created_at\":\"2026-12-12T09:14:00Z\",\"actor\":{\"kind\":\"app\",\"id\":\"k1\",\"name\":\"Marfa Browser\"},\"key_id\":null,\"action\":\"item.update\",\"resource_type\":\"item\",\"resource_id\":\"Lisbon in May\",\"client_ip\":null,\"details\":{}},"
    + "{\"id\":\"e2\",\"created_at\":\"2026-12-12T08:02:00Z\",\"actor\":{\"kind\":\"server\"},\"key_id\":null,\"action\":\"items.trash_purged\",\"resource_type\":\"items\",\"resource_id\":null,\"client_ip\":null,\"details\":{}},"
    + "{\"id\":\"e3\",\"created_at\":\"2026-12-11T21:30:00Z\",\"actor\":{\"kind\":\"app\",\"id\":\"k2\",\"name\":\"Safari\"},\"key_id\":null,\"action\":\"config.update\",\"resource_type\":\"setting\",\"resource_id\":\"trash_retention_days\",\"client_ip\":null,\"details\":{}}"
    + "]}"

private let renderSettings =
    "{\"data\":["
    + "{\"key\":\"name\",\"description\":\"Name\",\"value\":\"Mira\\u2019s Marfa\",\"default\":\"\",\"stored\":\"Mira\\u2019s Marfa\",\"rule\":\"\",\"together\":[],\"secret\":false},"
    + "{\"key\":\"trash_retention_days\",\"description\":\"Keep deleted items for\",\"value\":60,\"default\":30,\"stored\":60,\"rule\":\"\",\"together\":[],\"secret\":false},"
    + "{\"key\":\"audit_retention_days\",\"description\":\"Keep the audit log for\",\"value\":90,\"default\":90,\"stored\":null,\"rule\":\"\",\"together\":[],\"secret\":false},"
    + "{\"key\":\"enrichment_enabled\",\"description\":\"Read text from files and pictures\",\"value\":true,\"default\":true,\"stored\":null,\"rule\":\"\",\"together\":[],\"secret\":false},"
    + "{\"key\":\"sign_in_address\",\"description\":\"Sign-in address\",\"value\":\"https://mira.marfa.so\",\"default\":\"\",\"stored\":\"https://mira.marfa.so\",\"rule\":\"\",\"together\":[],\"secret\":false},"
    + "{\"key\":\"allow_private_addresses\",\"description\":\"Send to private addresses\",\"value\":false,\"default\":false,\"stored\":null,\"rule\":\"\",\"together\":[],\"secret\":false}"
    + "],\"rules\":[],\"start_only\":[]}"

private let renderConfig =
    "{\"instance_id\":\"\(renderInstanceID)\",\"enforcement\":{},\"enforcement_revision\":\"r1\","
    + "\"types_without_writer\":[],\"secrets_set\":[],"
    + "\"name\":\"Mira\\u2019s Marfa\",\"trash_retention_days\":60,\"audit_retention_days\":90,"
    + "\"enrichment_enabled\":true,\"sign_in_address\":\"https://mira.marfa.so\",\"allow_private_addresses\":false}"

/// Draws the Your Marfa pages with a made-up Marfa to pictures, with no window on the screen, so a page can be put beside
/// its design from the command line.
///
/// It runs only when `OWNER_PAGES_RENDER_DIR` names a folder to write to:
///
///     OWNER_PAGES_RENDER_DIR=/tmp/owner swift test --disable-keychain --filter OwnerPagesRenderTests
///
/// Each page draws with what the Marfa answers, from a script. Less access and offline draw the Overview and Storage
/// with a sign-in that holds less, and with a Marfa that does not answer. A sheet draws on its own, not over its page.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["OWNER_PAGES_RENDER_DIR"] != nil))
@MainActor struct OwnerPagesRenderTests {
    private static let size = NSSize(width: 1000, height: 1400)

    @Test(arguments: [ColorScheme.light, .dark])
    func drawsTheOverviewStorageAndTheLessAccessAndOfflinePages(colorScheme: ColorScheme) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["OWNER_PAGES_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"

        let answering = try await ScriptedMarfa.start { request in
            switch request.path {
            case "/overview": .ok(renderOverview)
            case "/attention": .ok(renderAttention)
            case "/update": .ok(renderUpdate)
            case "/metrics": .ok(renderMetrics)
            case "/health": .ok(renderHealth)
            case "/backups": .ok(renderBackups)
            case "/blobs/stores": .ok(renderStores)
            case "/blobs/orphans": .ok(renderOrphans)
            default: .refusal(404, "not_found")
            }
        }
        defer { answering.stop() }

        let all: Set<InstancePermission> = [.instanceRead, .instanceMaintain, .backupsManage, .blobsManage]
        let live = try surface(answering, held: all, state: .connected)
        await live.models.overview.reload()
        await live.models.health.reload()
        await live.models.backups.reload()
        await live.models.fileStores.reload()

        try draw(live.pane(for: .overview), "K17-Overview", folder, name, colorScheme)
        try draw(live.pane(for: .storage), "Y8-Storage", folder, name, colorScheme)

        let readOnly = try surface(answering, held: [.instanceRead], state: .connected)
        await readOnly.models.overview.reload()
        await readOnly.models.health.reload()
        await readOnly.models.backups.reload()
        try draw(readOnly.pane(for: .overview), "N4-Overview-Less-Access", folder, name, colorScheme)

        let noRead = try surface(answering, held: [], state: .connected)
        try draw(noRead.pane(for: .storage), "N4-Storage-Less-Access", folder, name, colorScheme)

        let offline = try surface(
            answering, held: all, state: .notAnswering(lastAnswered: Date(timeIntervalSince1970: 1_765_530_000)))
        await offline.models.overview.reload()
        await offline.models.health.reload()
        await offline.models.backups.reload()
        try draw(offline.pane(for: .overview), "N6-Overview-Offline", folder, name, colorScheme)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func drawsTheTypesTheTypePageTheNewTypeSheetAndTheTags(colorScheme: ColorScheme) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["OWNER_PAGES_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"

        let answering = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { answering.stop() }

        let types = [
            ItemType(id: "core.note", label: "Note", plural: "Notes", origin: .platform),
            ItemType(id: "core.file", label: "File", plural: "Files", origin: .platform),
            ItemType(
                id: "core.file.image", label: "Image", plural: "Images", parent: "core.file", origin: .platform),
            ItemType(
                id: "user.plant", label: "Plant", plural: "Plants",
                description: "A plant I look after, indoors or on the balcony.",
                revision: "r1", fields: Self.plantFields, icon: "lucide:sprout", feedDays: 30, origin: .registered),
            ItemType(
                id: "user.plant.fern", label: "Fern", plural: "Ferns", parent: "user.plant", revision: "r2",
                origin: .registered),
            ItemType(id: "github.issue", label: "Issue", plural: "Issues", revision: "r3", origin: .plugin),
        ]
        let counts = ["core.note": 412, "user.plant": 18, "github.issue": 7]
        let tags = [
            TagUse(name: "favorite", count: 23), TagUse(name: "travel", count: 126),
            TagUse(name: "house", count: 84), TagUse(name: "ideas", count: 84), TagUse(name: "music", count: 22),
        ]
        let live = try surface(
            answering, held: [.instanceRead, .schemaWrite], state: .connected, types: types, counts: counts, tags: tags)
        await live.models.types.reload()
        await live.models.tags.reload()
        // The same Marfa, with the sign-in holding no schema write: the type page shows what cannot change.
        let readOnly = try surface(
            answering, held: [.instanceRead], state: .connected, types: types, counts: counts, tags: tags)
        await readOnly.models.types.reload()

        try draw(live.pane(for: .types), "V3e-Types", folder, name, colorScheme)
        try draw(AnyView(TypePage(surface: live, id: "user.plant", back: {})), "K18-Type", folder, name, colorScheme)
        try draw(AnyView(TypePage(surface: readOnly, id: "user.plant", back: {})), "N4-Type", folder, name, colorScheme)
        try draw(
            AnyView(NewTypeSheet(surface: live, isPresented: .constant(true), made: { _ in })),
            "New-Type-Sheet", folder, name, colorScheme)
        try draw(live.pane(for: .tags), "Y-Tags", folder, name, colorScheme)
    }

    /// The fields of the made-up plant type: text, a choice, a date and a status, as the type page's table shows them.
    private static let plantFields: [TypeField] = [
        TypeField(
            name: "name", label: "Name", type: "string", required: true, description: "Names the item",
            declaredBy: "user.plant"),
        TypeField(name: "species", label: "Species", type: "string", required: true, declaredBy: "user.plant"),
        TypeField(
            name: "light", label: "Light", type: "enum", declaredBy: "user.plant",
            definition: JSONObject(members: [
                JSONMember(
                    key: "enum_values", value: .array([.string("Shade"), .string("Part sun"), .string("Full sun")]))
            ])),
        TypeField(name: "watered", label: "Watered", type: "date", declaredBy: "user.plant"),
        TypeField(
            name: "status", label: "Status", type: "status", declaredBy: "user.plant",
            definition: JSONObject(members: [
                JSONMember(
                    key: "status_values",
                    value: .array([
                        .object(
                            JSONObject(members: [
                                JSONMember(key: "value", value: .string("Thriving")),
                                JSONMember(key: "group", value: .string("in_progress")),
                            ])),
                        .object(
                            JSONObject(members: [
                                JSONMember(key: "value", value: .string("Needs care")),
                                JSONMember(key: "group", value: .string("not_started")),
                            ])),
                        .object(
                            JSONObject(members: [
                                JSONMember(key: "value", value: .string("Lost")),
                                JSONMember(key: "group", value: .string("canceled")),
                            ])),
                    ]))
            ])),
    ]

    @Test(arguments: [ColorScheme.light, .dark])
    func drawsYouSignInsAppsKeysAndTheirSheets(colorScheme: ColorScheme) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["OWNER_PAGES_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"
        let answering = try await ScriptedMarfa.start { request in
            switch request.path {
            case "/profile": .ok(renderProfile)
            case "/owner/passkeys": .ok(renderPasskeys)
            case "/owner/sign-ins": .ok(renderSignIns)
            case "/keys/current": .ok(renderOwnKey)
            case "/keys": .ok(renderKeys)
            case "/grants": .ok(renderGrants)
            case "/app-vendors/app.claude/data": .ok(renderAppData)
            default: .refusal(404, "not_found")
            }
        }
        defer { answering.stop() }

        let live = try surface(answering, held: Set(InstancePermission.allCases), state: .connected)
        await live.readSectionCounts()
        #expect(live.sectionCounts == [.signIns: 5, .apps: 2, .keys: 3])

        try draw(live.pane(for: .you), "Y5-You", folder, name, colorScheme)
        try draw(live.pane(for: .signIns), "Y6-Sign-Ins", folder, name, colorScheme)
        try draw(live.pane(for: .apps), "Y7-Apps", folder, name, colorScheme)
        try draw(live.pane(for: .keys), "K20-Keys", folder, name, colorScheme)

        let keys = live.models.keys
        try draw(AnyView(NewKeySheet(keys: keys, types: [])), "K20-New-Key", folder, name, colorScheme, Self.sheet)
        let shown = ShownKeyValue(keyID: "k-9", value: "mk_example_0000000000000000000000000000000000000000")
        try draw(
            AnyView(ShownKeySheet(shown: shown, done: {})), "K20-New-Key-Created", folder, name, colorScheme,
            Self.sheet)
        let apps = live.models.apps
        let claude = try #require(apps.grants.first { $0.clientName == "Claude" })
        try draw(
            AnyView(DisconnectSheet(apps: apps, account: live.models.account, grant: claude)), "Y7-Disconnect", folder,
            name, colorScheme, Self.sheet)
    }

    private static let sheet = NSSize(width: 700, height: 900)

    @Test(arguments: [ColorScheme.light, .dark])
    func drawsTheJobsActivitySettingsAndFoldersPages(colorScheme: ColorScheme) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["OWNER_PAGES_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"

        let answering = try await ScriptedMarfa.start { request in
            switch request.path {
            case "/housekeeping": .ok(renderJobs)
            case "/metrics": .ok(renderMetrics)
            case "/health": .ok(renderHealth)
            case "/audit": .ok(renderAudit)
            case "/config/settings": .ok(renderSettings)
            case "/config": .ok(renderConfig)
            default: .refusal(404, "not_found")
            }
        }
        defer { answering.stop() }

        let held: Set<InstancePermission> = [.instanceRead, .instanceMaintain, .configManage, .auditRead]
        let live = try surface(answering, held: held, state: .connected, folders: RenderFolders())
        await live.models.health.reload()
        await live.models.auditLog.reload()
        await live.models.settings.reload()

        try draw(live.pane(for: .jobs), "Y-Jobs", folder, name, colorScheme)
        try draw(live.pane(for: .activity), "V3c-Activity", folder, name, colorScheme)
        try draw(live.pane(for: .settings), "V3b-Settings", folder, name, colorScheme)
        try draw(live.pane(for: .folders), "V3d-Folders", folder, name, colorScheme)
    }

    private func surface(
        _ scripted: ScriptedMarfa, held: Set<InstancePermission>, state: OwnerConnection,
        types: [ItemType] = [], counts: [String: Int] = [:], tags: [TagUse] = [],
        folders: any OwnerFolders = NoFolders()
    ) throws -> OwnerSurface {
        OwnerSurface(
            server: try scripted.server(), held: held, scopes: nil, instanceID: renderInstanceID, clientID: nil,
            instanceHost: "mine.test.marfa.so", unsaved: nil, navigation: NavigationHub(),
            sync: RenderSync(state: state), types: { types }, typeCounts: { counts },
            tags: { TagReading(tags: tags, completeness: .complete) }, folders: folders, signOut: {},
            signInAgain: { _ in })
    }

    private func draw(
        _ view: AnyView, _ page: String, _ folder: URL, _ name: String, _ colorScheme: ColorScheme,
        _ size: NSSize = size
    ) throws {
        try OffscreenRender.writeAtEachTextSize(
            to: folder.appending(path: "\(page)-\(name).png"), in: colorScheme, size: size
        ) { view.interfaceTextSize($0).background(DesignColor.sheet) }
    }

}

/// A folder this Mac keeps in step with the made-up Marfa.
private struct RenderFolders: OwnerFolders {
    func list() async throws -> [ListedFolder] {
        [ListedFolder(directory: URL(filePath: "/Users/mira/Notes", directoryHint: .isDirectory), folderId: "f-notes")]
    }

    func remove(_ directory: URL) async throws -> FolderRemoval {
        throw MarfaError.invalid(message: "Stop is not drawn")
    }

    func revoke(_ folderID: String) async throws {
        throw MarfaError.invalid(message: "Stop is not drawn")
    }
}

/// A copy's sync as the render shows it, fixed in the state the picture needs.
@MainActor @Observable
final class RenderSync: OwnerSync {
    var state: OwnerConnection
    var lastCaughtUp: Date? = Date(timeIntervalSince1970: 1_765_530_000)
    var unsentCount = 0

    init(state: OwnerConnection) { self.state = state }

    func catchUpNow() async {}
}
