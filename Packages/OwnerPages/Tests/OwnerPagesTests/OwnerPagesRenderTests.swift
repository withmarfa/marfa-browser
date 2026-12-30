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
    + "\"description\":\"The backup folder did not answer on 11 Dec.\"},"
    + "{\"kind\":\"setting\",\"reference\":\"backup_path\",\"title\":\"Backups have nowhere to go\","
    + "\"description\":\"Set `backup_path` with `PATCH /config` to keep backups.\"}]}"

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
    + "\"reported_at\":\"2026-12-11T20:00:00Z\"}],\"next\":null,\"count\":1,\"size_bytes\":2048000,"
    + "\"found_at\":\"2026-12-11T20:00:00Z\"}"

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

/// The one item the render log names that the copy holds; the other is gone.
private let renderTitles = ["01jf8m2q": "Lisbon in May"]

private let renderAudit =
    "{\"data\":["
    + "{\"id\":\"e1\",\"created_at\":\"2026-12-12T09:14:00Z\",\"actor\":{\"kind\":\"app\",\"id\":\"k1\",\"name\":\"Marfa Browser\"},\"key_id\":null,\"action\":\"item.update\",\"resource_type\":\"item\",\"resource_id\":\"01jf8m2q\",\"client_ip\":null,\"details\":{}},"
    + "{\"id\":\"e4\",\"created_at\":\"2026-12-12T08:40:00Z\",\"actor\":{\"kind\":\"app\",\"id\":\"k1\",\"name\":\"Marfa Browser\"},\"key_id\":null,\"action\":\"item.create\",\"resource_type\":\"item\",\"resource_id\":\"01a28e3b\",\"client_ip\":null,\"details\":{}},"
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

private let renderWebhooks =
    "{\"data\":[{\"id\":\"wh-1\",\"url\":\"https://digest.mira.dev/hooks/marfa\","
    + "\"events\":[\"item.created\",\"item.updated\"],\"type_filter\":\"user.bookmark\",\"active\":true,"
    + "\"version\":2,\"created_at\":\"2026-12-01T10:00:00Z\",\"updated_at\":\"2026-12-01T10:00:00Z\","
    + "\"maker\":{\"kind\":\"app\",\"id\":\"client-9\",\"name\":\"Claude Code\"}},"
    + "{\"id\":\"wh-2\",\"url\":\"https://home.mira.dev/marfa/attention\",\"events\":[\"attention.raised\"],"
    + "\"type_filter\":null,\"active\":true,\"version\":5,\"created_at\":\"2026-12-02T10:00:00Z\","
    + "\"updated_at\":\"2026-12-02T10:00:00Z\",\"maker\":{\"kind\":\"app\",\"id\":\"client-1\","
    + "\"name\":\"Marfa Browser\"}}]}"

private func renderDelivery(_ id: String, _ status: String, _ code: Int?, _ attempt: Int, _ at: String) -> String {
    "{\"id\":\"\(id)\",\"status\":\"\(status)\",\"webhook_id\":\"wh-2\",\"event_type\":\"attention.raised\","
        + "\"status_code\":\(code.map(String.init) ?? "null"),\"attempt\":\(attempt),\"succeeded\":\(status == "succeeded"),\"error\":null,"
        + "\"created_at\":\"\(at)\"}"
}

private let renderDeliveries =
    "{\"data\":["
    + [
        renderDelivery("d4", "pending", 502, 3, "2026-12-12T09:02:00Z"),
        renderDelivery("d3", "failed", 502, 8, "2026-12-12T07:31:00Z"),
        renderDelivery("d2", "succeeded", 200, 1, "2026-12-11T22:05:00Z"),
        renderDelivery("d1", "canceled", nil, 0, "2026-12-10T08:00:00Z"),
    ].joined(separator: ",") + "],\"next_cursor\":null}"

private let renderBackupList =
    "{\"data\":["
    + [
        ("2026-12-12T03", 222_298_112), ("2026-12-12T02", 222_298_112), ("2026-12-11T23", 221_249_536),
        ("2026-12-02T03", 219_152_384),
    ]
    .map { name, size in
        "{\"name\":\"backup-\(name)\",\"instance_id\":\"\(renderInstanceID)\",\"created_at\":\"\(name):00:00Z\","
            + "\"size_bytes\":\(size)}"
    }.joined(separator: ",")
    + ",{\"name\":\"backup-2026-11-30T03\",\"instance_id\":\"01a1011b-0000-7000-8000-000000000002\","
    + "\"created_at\":\"2026-11-30T03:00:00Z\",\"size_bytes\":218103808}]}"

private let renderBackupSettings =
    "{\"data\":[{\"key\":\"backup_path\",\"description\":\"d\",\"value\":\"/Volumes/Backups/marfa\","
    + "\"default\":null,\"stored\":null,\"rule\":\"none\",\"together\":[],\"secret\":false,\"set\":true},"
    + "{\"key\":\"backup_interval_seconds\",\"description\":\"d\",\"value\":3600,\"default\":3600,"
    + "\"stored\":null,\"rule\":\"none\",\"together\":[],\"secret\":false,\"set\":false}],"
    + "\"rules\":[],\"start_only\":[]}"

private let renderRestoreReport =
    "{\"imported\":38,\"duplicates\":4120,\"blobs_imported\":12,\"edges_imported\":40,\"types_registered\":1,"
    + "\"secrets_to_set\":[\"object_store_secret_access_key\"],\"types_without_writer\":[\"user.reading\"],"
    + "\"previous_instance\":{\"instance_id\":\"01a1011b-0000-7000-8000-000000000002\",\"destination\":\"folder\","
    + "\"kept_by_previous_instance\":[\"backups/01a1011b-0000-7000-8000-000000000002\"],\"message\":"
    + "\"The previous instance's backups stay in the backup folder. Delete them only once it no longer runs.\"}}"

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
        // Under the pointer, a parent's icon is the chevron that hides its subtypes, or shows them once hidden.
        try draw(
            AnyView(TypesPage(surface: live, hoveredID: "user.plant")), "V3e-Types-Hovered", folder, name, colorScheme)
        try draw(
            AnyView(TypesPage(surface: live, collapsed: ["core.file"], hoveredID: "core.file")),
            "V3e-Types-Closed-Hovered", folder, name, colorScheme)
        // With the keyboard, the row it is on is filled as current and ringed.
        try await drawHoldingKeyboard(
            TypesPage(surface: live, keyboardOn: "core.file"), "V3e-Types-Keyboard", folder, name, colorScheme)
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
            case "/keys" where request.method == "POST":
                .refusal(
                    403, "forbidden", "needs more",
                    details: #"{"grant":{"kind":"extension","name":"app.cursor","level":"write"}}"#)
            case "/keys": .ok(renderKeys)
            case "/grants": .ok(renderGrants)
            case "/app-vendors/app.claude/data": .ok(renderAppData)
            default: .refusal(404, "not_found")
            }
        }
        defer { answering.stop() }

        let live = try surface(answering, held: Set(InstancePermission.allCases), state: .connected)
        await live.readSectionCounts()
        #expect(live.sectionCounts[.signIns] == 5)
        #expect(live.sectionCounts[.apps] == 2)
        #expect(live.sectionCounts[.keys] == 3)

        try draw(live.pane(for: .you), "Y5-You", folder, name, colorScheme)
        try draw(live.pane(for: .signIns), "Y6-Sign-Ins", folder, name, colorScheme)
        try draw(live.pane(for: .apps), "Y7-Apps", folder, name, colorScheme)
        try draw(live.pane(for: .keys), "K20-Keys", folder, name, colorScheme)

        try draw(
            AnyView(NewKeySheet(surface: live)), "K20-New-Key", folder, name, colorScheme, size: Self.sheet)
        let refused = try surface(
            answering, held: Set(InstancePermission.allCases), state: .connected, clientID: "browser")
        refused.models.keys.choices.label = "Reading list"
        #expect(await refused.models.keys.create() == nil)
        try draw(
            AnyView(NewKeySheet(surface: refused)), "K20-New-Key-Refused", folder, name, colorScheme, size: Self.sheet)
        let shown = ShownKeyValue(keyID: "k-9", value: "mk_example_0000000000000000000000000000000000000000")
        try draw(
            AnyView(ShownKeySheet(shown: shown, done: {})), "K20-New-Key-Created", folder, name, colorScheme,
            size: Self.sheet)
        let apps = live.models.apps
        let claude = try #require(apps.grants.first { $0.clientName == "Claude" })
        try draw(
            AnyView(DisconnectSheet(apps: apps, account: live.models.account, grant: claude)), "Y7-Disconnect", folder,
            name, colorScheme, size: Self.sheet)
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
        let folders = live.models.folders
        await folders.removeFromThisMac(try #require(folders.folders.first))
        try draw(live.pane(for: .folders), "V3d-Folders-Stopped", folder, name, colorScheme)
    }

    private func surface(
        _ scripted: ScriptedMarfa, held: Set<InstancePermission>, state: OwnerConnection,
        types: [ItemType] = [], counts: [String: Int] = [:], tags: [TagUse] = [],
        folders: any OwnerFolders = NoFolders(), clientID: String? = nil
    ) throws -> OwnerSurface {
        OwnerSurface(
            server: try scripted.server(), held: held, scopes: nil, instanceID: renderInstanceID, clientID: clientID,
            instanceHost: "mine.test.marfa.so", unsaved: nil, navigation: NavigationHub(),
            sync: RenderSync(state: state), types: { types }, heldTypes: { [] }, typeCounts: { _ in counts },
            tags: { TagReading(tags: tags, completeness: .complete) }, itemTitles: { _ in renderTitles },
            folders: folders, thisMacHost: FakeThisMacHost(), bridge: FakeBridge(), signOut: {},
            signInAgain: { _ in })
    }

    private func draw(
        _ view: AnyView, _ page: String, _ folder: URL, _ name: String, _ colorScheme: ColorScheme,
        size: NSSize = Self.size
    ) throws {
        try OffscreenRender.writeAtEachTextSize(
            to: folder.appending(path: "\(page)-\(name).png"), in: colorScheme, size: size
        ) { view.interfaceTextSize($0).background(DesignColor.sheet) }
    }

    /// Draws `view` as `draw` does, in a window that takes the keyboard, once the view has taken it.
    private func drawHoldingKeyboard(
        _ view: some View, _ page: String, _ folder: URL, _ name: String, _ colorScheme: ColorScheme
    ) async throws {
        for textSize in OffscreenRender.textSizes {
            let host = NSHostingView(
                rootView: view.interfaceTextSize(textSize).background(DesignColor.sheet)
                    .environment(\.colorScheme, colorScheme).environment(\.locale, Locale(identifier: "en_GB")))
            host.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
            let window = KeyWindow(
                contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.borderless], backing: .buffered,
                defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            defer { window.close() }
            try await settle(window) { window.firstResponder !== window }
            try OffscreenRender.png(OffscreenRender.bitmap(of: host)).write(
                to: OffscreenRender.url(folder.appending(path: "\(page)-\(name).png"), at: textSize))
        }
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func drawsTheWebhooksAndBackupsTheirSheetsAndTheRestoreAlert(colorScheme: ColorScheme) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["OWNER_PAGES_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"
        let page = NSSize(width: 1210, height: 850)

        let answering = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/webhooks"): .ok(renderWebhooks)
            case ("GET", "/webhooks/wh-2/deliveries"): .ok(renderDeliveries)
            case ("GET", "/backups"): .ok(renderBackupList)
            case ("GET", "/config/settings"): .ok(renderBackupSettings)
            case ("POST", "/backups/\(renderInstanceID)/backup-2026-12-12T03/restore"): .ok(renderRestoreReport)
            default: .refusal(404, "not_found")
            }
        }
        defer { answering.stop() }
        let empty = try await ScriptedMarfa.start { request in
            request.path == "/config/settings"
                ? .ok("{\"data\":[],\"rules\":[],\"start_only\":[]}") : .ok("{\"data\":[]}")
        }
        defer { empty.stop() }

        let held: Set<InstancePermission> = [.instanceRead, .webhooksManage, .backupsManage, .configManage]
        let live = try surface(answering, held: held, state: .connected, clientID: "client-1")
        await live.models.webhooks.reload()
        let own = try #require(live.models.webhooks.webhooks.first { $0.id == "wh-2" })
        await live.models.webhooks.showDeliveries(of: own)
        await live.models.backups.reload()
        await live.models.settings.reload()
        try draw(live.pane(for: .webhooks), "Y-Webhooks", folder, name, colorScheme, size: page)
        try draw(live.pane(for: .backups), "V3a-Backups", folder, name, colorScheme, size: page)

        let none = try surface(empty, held: held, state: .connected)
        await none.models.webhooks.reload()
        await none.models.backups.reload()
        await none.models.settings.reload()
        try draw(none.pane(for: .webhooks), "Y-Webhooks-Empty", folder, name, colorScheme, size: page)
        try draw(none.pane(for: .backups), "V3a-Backups-Nowhere", folder, name, colorScheme, size: page)

        let sheet = NSSize(width: 520, height: 560)
        try draw(
            AnyView(WebhookSheet(surface: live, mode: .new, isPresented: .constant(true))),
            "Y-New-Webhook-Sheet", folder, name, colorScheme, size: sheet)
        let secret = ShownWebhookSecret(webhookID: "wh-2", value: "whsec_3f9a1c07e2b84d5f96a0c1e7b2d48f6a")
        try draw(
            AnyView(WebhookSecretSheet(secret: secret, done: {})), "Y-Webhook-Secret-Sheet", folder, name, colorScheme,
            size: NSSize(width: 520, height: 260))

        let restoring = BackupsModel(
            context: OwnerContext(
                server: try answering.server(), grants: FixedGrants.everything, instanceID: renderInstanceID,
                confirm: { _ throws(MarfaError) in }))
        await restoring.reload()
        let backup = try #require(restoring.backups.first)
        await restoring.restore(backup, confirmingWith: nil)
        let report = try #require(restoring.restored)
        try draw(
            AnyView(RestoreReportSheet(report: report, done: {})), "V3a-Restore-Report", folder, name, colorScheme,
            size: NSSize(width: 520, height: 520))

        try drawAlert(
            title: Words.backupRestoreTitle(Words.when(backup.createdAt)), message: Words.backupsRestoreMessage.string,
            confirm: Words.backupsRestore.string, cancel: Words.backupsCancel.string,
            to: folder.appending(path: "V3a-Restore-Alert-\(name).png"), colorScheme)
    }

    /// Draws the system alert a restore asks with, laid out as the system lays it out, with Cancel as the default.
    private func drawAlert(
        title: String, message: String, confirm: String, cancel: String, to url: URL, _ colorScheme: ColorScheme
    ) throws {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        let confirmButton = alert.addButton(withTitle: confirm)
        confirmButton.hasDestructiveAction = true
        confirmButton.keyEquivalent = ""
        let cancelButton = alert.addButton(withTitle: cancel)
        cancelButton.keyEquivalent = "\r"
        alert.window.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        alert.layout()
        alert.window.displayIfNeeded()
        let frame = try #require(alert.window.contentView?.superview)
        try OffscreenRender.png(OffscreenRender.bitmap(of: frame)).write(to: url)
    }

}

/// A folder this Mac keeps in step with the made-up Marfa.
private struct RenderFolders: OwnerFolders {
    func list() async throws -> [ListedFolder] {
        [ListedFolder(directory: URL(filePath: "/Users/mira/Notes", directoryHint: .isDirectory), folderId: "f-notes")]
    }

    func remove(_ directory: URL) async throws -> StoppedFolder {
        StoppedFolder(
            listedCopy: StoppedFolder.Copy(
                folder: "01a1f46f-bed0-7310-bb7c-840868eb64ac", id: "01a1f470-2c11-7d52-9a0e-4b6d1f83c2aa"))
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
