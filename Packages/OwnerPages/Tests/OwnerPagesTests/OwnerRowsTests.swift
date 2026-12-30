import Foundation
import Marfa
import MarfaAPI
import Synchronization
import Testing

@testable import OwnerPages

private let instance = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"

/// One housekeeping job as the Marfa answers it.
private func job(_ name: String, running: Bool = false, outcome: String? = nil) -> String {
    let since = running ? "\"2026-12-12T09:00:00Z\"" : "null"
    let last = outcome.map { "\"\($0)\"" } ?? "null"
    return
        "{\"name\":\"\(name)\",\"interval_seconds\":3600,\"next_run_at\":\"2026-12-12T10:00:00Z\",\"running_since\":\(since),\"last_started_at\":null,\"last_finished_at\":null,\"last_outcome\":\(last),\"last_error\":null,\"last_result\":null}"
}

private func edgeEntry(_ id: String, _ type: String) -> String {
    entry(id, action: "edge.create", resource: "edge", id: "e_\(id)", details: "{\"edge_type\":\"\(type)\"}")
}

/// Hands out the page number of each read, so a scripted server can answer each page in turn.
private final class PageCounter: Sendable {
    private let count = Mutex(0)
    var calls: Int { count.withLock { $0 } }
    func next() -> Int {
        count.withLock {
            $0 += 1
            return $0
        }
    }
}

private func configJSON() -> String {
    "{\"instance_id\":\"\(instance)\",\"enforcement\":{},\"enforcement_revision\":\"r1\",\"types_without_writer\":[],\"secrets_set\":[\"object_store_secret_access_key\"]}"
}

private let settingsListing =
    "{\"data\":["
    + "{\"key\":\"trash_retention_days\",\"description\":\"Keep deleted items for\",\"value\":60,\"default\":60,\"stored\":null,\"rule\":\"\",\"together\":[],\"secret\":false},"
    + "{\"key\":\"name\",\"description\":\"Name\",\"value\":\"Mira\",\"default\":\"\",\"stored\":\"Mira\",\"rule\":\"\",\"together\":[],\"secret\":false},"
    + "{\"key\":\"sign_in_address\",\"description\":\"Sign-in address\",\"value\":\"https://mira.marfa.so\",\"default\":\"\",\"stored\":null,\"rule\":\"\",\"together\":[],\"secret\":false}"
    + "],\"rules\":[],\"start_only\":[]}"

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct OwnerRowsTests {
    @Test func aRunningJobAndOneThatFailedOrIsHeldAreMarkedAndTheRestAreNot() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch request.path {
            case "/housekeeping":
                .ok(
                    "{\"data\":["
                        + [
                            job("trash-purge", running: true),
                            job("backup", outcome: "failed"),
                            job("heartbeat", outcome: "held"),
                            job("feed-expiry", outcome: "succeeded"),
                            job("version-thinning"),
                        ].joined(separator: ",")
                        + "]}")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }

        let jobs = try await scripted.server().housekeepingJobs()
        let statuses = Dictionary(uniqueKeysWithValues: jobs.map { ($0.name, JobStatus($0)) })

        #expect(statuses["trash-purge"] == .running)
        #expect(statuses["backup"] == .failed)
        #expect(statuses["heartbeat"] == .held)
        #expect(statuses["feed-expiry"] == .succeeded)
        #expect(statuses["version-thinning"] == .notRun)
        #expect(statuses.filter { $0.value.isMarked }.count == 3)
        #expect(!JobStatus.succeeded.isMarked)
    }

    @Test func jobIntervalsAndTitlesAreWordedForTheOwner() {
        #expect(JobWords.every(seconds: 60) == "Every Minute")
        #expect(JobWords.every(seconds: 3_600) == "Every Hour")
        #expect(JobWords.every(seconds: 86_400) == "Every Day")
        #expect(JobWords.every(seconds: 7_200) == "Every 2 hours")
        #expect(JobWords.every(seconds: 300) == "Every 5 minutes")
        #expect(JobWords.every(seconds: 90) == "Every 90 seconds")
        #expect(JobWords.title("trash-purge") == "Empty the Bin")
        #expect(JobWords.title("a-job-we-do-not-know") == "a-job-we-do-not-know")
    }

    @Test func settingsAreTypedByName() {
        let typed = SettingKeys.control(for: "trash_retention_days")
        let flag = SettingKeys.control(for: "allow_private_addresses")
        let list = SettingKeys.control(for: "addresses")
        let unknown = SettingKeys.control(for: "a_name_we_do_not_type")
        if case .int = typed {} else { Issue.record("not an Int control") }
        if case .bool = flag {} else { Issue.record("not a Bool control") }
        if case .readOnly = list {} else { Issue.record("a list should be read only") }
        if case .readOnly = unknown {} else { Issue.record("an unknown name should be read only") }
        guard case .bool(.fileFetchEnabled) = SettingKeys.control(for: "file_fetch_enabled"),
            case .int(.fileFetchMaxBytes) = SettingKeys.control(for: "file_fetch_max_bytes"),
            case .int(.fileFetchTimeoutSeconds) = SettingKeys.control(for: "file_fetch_timeout_seconds")
        else {
            Issue.record("a file fetch setting has no control")
            return
        }
        #expect(SettingKeys.unit(for: "trash_retention_days") == .days)
        #expect(SettingKeys.unit(for: "max_request_bytes") == .bytes)
        #expect(SettingKeys.group(for: "trash_retention_days") == .retention)
        #expect(SettingKeys.group(for: "sign_in_address") == .access)
        #expect(SettingKeys.group(for: "file_fetch_enabled") == .access)
        #expect(SettingKeys.group(for: "heartbeat_url") == .other)
    }

    @Test func searchKeepsTheSectionsThatHoldEveryWordTyped() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch request.path {
            case "/config/settings": .ok(settingsListing)
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let entries = try await scripted.server().settings().settings

        let all = SettingsPage.groups(entries, matching: "")
        #expect(all.map(\.group) == [.general, .retention, .access])

        let deleted = SettingsPage.groups(entries, matching: "keep deleted")
        #expect(deleted.map(\.group) == [.retention])
        #expect(deleted.first?.entries.map(\.key) == ["trash_retention_days"])

        #expect(SettingsPage.groups(entries, matching: "keep marfa").isEmpty)
    }

    @Test func aRefusedChangeReturnsAndTheSecretIsNeverReadBack() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/config/settings"): .ok(settingsListing)
            case ("GET", "/config"): .ok(configJSON())
            case ("PATCH", "/config"): .refusal(400, "invalid_value", "The value is out of range.")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let settings = SettingsModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance))
        await settings.reload()

        let failure = await settings.change(confirmingWith: nil) { $0.set(.trashRetentionDays, to: 100_000_000) }

        #expect(failure != nil)
        #expect(settings.isSet(.objectStoreSecretAccessKey))
        #expect(settings.value(.objectStoreSecretAccessKey) == nil)
    }

    @Test func activityReadsAPageAndThenTheNextOnlyWhenAsked() async throws {
        let counter = PageCounter()
        let scripted = try await ScriptedMarfa.start { request in
            switch request.path {
            case "/audit":
                if counter.next() == 1 {
                    .ok(
                        "{\"data\":[\(entry("a1")),\(entry("a2"))],\"next_cursor\":\"c1\"}")
                } else {
                    .ok("{\"data\":[\(entry("a3"))]}")
                }
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let log = AuditLogModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance))

        await log.reload()
        #expect(log.entries.map(\.id) == ["a1", "a2"])
        #expect(log.next == "c1")

        await log.loadMore()
        #expect(log.entries.map(\.id) == ["a1", "a2", "a3"])
        #expect(log.next == nil)
    }

    @Test func activityNamesEachPagesItemsByTitleFromOneReadOfThatPage() async throws {
        let counter = PageCounter()
        let scripted = try await ScriptedMarfa.start { request in
            switch request.path {
            case "/audit":
                if counter.next() == 1 {
                    .ok(
                        "{\"data\":[\(entry("a1", item: "i1")),\(entry("a2", item: "i2")),\(entry("a3", item: "i1"))],"
                            + "\"next_cursor\":\"c1\"}")
                } else {
                    .ok("{\"data\":[\(entry("a4", item: "i1")),\(entry("a5", item: "i3"))]}")
                }
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let titles = RecordingTitles(["i1": "Lisbon in May", "i3": ""])
        let log = AuditLogModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance),
            titles: titles)

        await log.reload()
        await log.loadMore()

        #expect(titles.asked == [["i1", "i2"], ["i3"]])
        #expect(
            log.entries.map { ActivityPage.what($0, in: log) } == [
                "Lisbon in May", "Item not on this Mac", "Lisbon in May", "Lisbon in May", "Untitled",
            ])
    }

    @Test func activitySaysWhatWasDoneInPlainWords() {
        #expect(ActivityPage.verb(of: "item.create") == "Created")
        #expect(ActivityPage.verb(of: "item.update") == "Edited")
        #expect(ActivityPage.verb(of: "items.trash") == "Moved to Bin")
        #expect(ActivityPage.verb(of: "item.purge") == "Deleted for good")
        #expect(ActivityPage.verb(of: "webhook.delete") == "Deleted")
        #expect(ActivityPage.verb(of: "type.register") == "Added")
        #expect(ActivityPage.verb(of: "config.update") == "Changed")
        #expect(ActivityPage.verb(of: "key.revoke") == "Revoked")
        #expect(ActivityPage.verb(of: "connector.rewrite_request") == "Rewrite requested")
        #expect(ActivityPage.verb(of: "items.trash_named") == "Moved to Bin")
        #expect(ActivityPage.verb(of: "rows.write") == "Rows changed")
        #expect(ActivityPage.verb(of: "auth.sign_in.success") == "Signed in")
        #expect(ActivityPage.verb(of: "owner.passkey.added") == "Added")
        #expect(ActivityPage.verb(of: "connector.hold") == "Connector hold")
        let named = [
            "connector.pause": "Paused", "connector.resume": "Resumed", "connector.run_request": "Run requested",
            "connector.interval": "Schedule changed", "connector.interval_clear": "Schedule removed",
            "owner.recovery_code.exchanged": "Recovery code used",
            "instance.setup_ticket.issued": "Setup code issued", "auth.code.replayed": "Sign-in code used again",
            "app_vendor.move": "Moved", "plugin.connector_assign": "Assigned", "blob.fetch": "Fetched",
            "mcp.file_fetch": "Fetched",
        ]
        for (action, shown) in named { #expect(ActivityPage.verb(of: action) == shown, "\(action)") }
    }

    @Test func activityNamesAThingByItsKindNeverItsIdentifier() async throws {
        let entries = [
            entry("a1", action: "edge.create", resource: "edge", id: "01a28ece", details: "{\"edge_type\":\"about\"}"),
            entry("a2", action: "edge.delete", resource: "edge", id: "01a28ecf", details: "{\"edge_type\":\"gone\"}"),
            entry("a3", action: "key.create", resource: "key", id: "k_7f3a"),
            entry("a4", action: "type.register", resource: "type", id: "acme.recipe"),
            entry("a5", action: "passkey.added", resource: "passkey", id: "p_1", details: "{\"name\":\"MacBook\"}"),
            entry("a6", action: "unheard.thing", resource: "unheard_thing", id: "u_1"),
            entry("a7", action: "edges.bulk", resource: "edges.bulk", details: "{\"total\":3}"),
            entry("a8", action: "edges.bulk", resource: "edges.bulk", id: "01a28ed0", details: "{\"total\":3}"),
        ]
        let scripted = try await ScriptedMarfa.start { request in
            switch request.path {
            case "/audit": .ok("{\"data\":[\(entries.joined(separator: ","))]}")
            case "/edge-types": .ok("{\"data\":[\(edgeType("about", label: "About"))]}")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let log = AuditLogModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance))

        await log.reload()

        #expect(
            log.entries.map { ActivityPage.what($0, in: log) } == [
                "About", "Edge", "Key", "Type acme.recipe", "Passkey MacBook", "Unheard thing", "3 edges", "Edge",
            ])
    }

    /// The edge types are read again when a page names one without a label, as after a failed read or a new type,
    /// but at most once for each reload, and a failed read keeps the labels already read.
    @Test func activityReadsTheEdgeTypesAgainOnlyForALabelItLacks() async throws {
        let (about, later, laterAgain) = (edgeEntry("a1", "about"), edgeEntry("a2", "later"), edgeEntry("a3", "later"))
        let edgeTypesRead = PageCounter()
        let scripted = try await ScriptedMarfa.start { request in
            switch request.path {
            case "/audit" where request.query.contains("cursor"): .ok("{\"data\":[\(laterAgain)]}")
            case "/audit": .ok("{\"data\":[\(about),\(later)],\"next_cursor\":\"c1\"}")
            case "/edge-types":
                switch edgeTypesRead.next() {
                case 1: .refusal(500, "internal_error")
                case 2: .ok("{\"data\":[\(edgeType("about", label: "About"))]}")
                case 3: .refusal(500, "internal_error")
                default:
                    .ok("{\"data\":[\(edgeType("about", label: "About")),\(edgeType("later", label: "Later"))]}")
                }
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let log = AuditLogModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance))
        let shown = { log.entries.map { ActivityPage.what($0, in: log) } }

        await log.reload()
        #expect(edgeTypesRead.calls == 1)
        #expect(shown() == ["Edge", "Edge"])

        await log.reload()
        await log.loadMore()
        #expect(edgeTypesRead.calls == 2)
        #expect(shown() == ["About", "Edge", "Edge"])

        await log.reload()
        #expect(edgeTypesRead.calls == 3)
        #expect(shown() == ["About", "Edge"])

        await log.reload()
        #expect(edgeTypesRead.calls == 4)
        #expect(shown() == ["About", "Later"])

        await log.reload()
        #expect(edgeTypesRead.calls == 4)
    }

    @Test func activityCountsASetOfItemsAndNamesTheOneItemOfASet() async throws {
        let entries = [
            entry(
                "a1", action: "items.trash", resource: "items.trash", details: "{\"ids\":[\"i1\",\"i2\"],\"trashed\":2}"
            ),
            entry("a2", action: "items.trash_named", resource: "items.trash_named", details: "{\"ids\":[\"i3\"]}"),
            entry("a3", action: "items.bulk", resource: "items.bulk", details: "{\"total\":4}"),
            entry("a4", action: "items.bulk", resource: "items.bulk", id: "i1", details: "{\"total\":4}"),
            entry("a5", action: "items.feed_expired", resource: "item", details: "{\"item_ids\":[\"i1\",\"i2\"]}"),
            entry("a6", action: "items.trash_purged", resource: "item", details: "{\"deleted\":5}"),
            entry("a7", action: "items.trash", resource: "items.trash", details: "{\"ids\":[\"i9\"]}"),
        ]
        let scripted = try await ScriptedMarfa.start { request in
            request.path == "/audit"
                ? .ok("{\"data\":[\(entries.joined(separator: ","))]}") : .refusal(404, "not_found")
        }
        defer { scripted.stop() }
        let titles = RecordingTitles(["i1": "Lisbon in May", "i3": "Reading list"])
        let log = AuditLogModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance),
            titles: titles)

        await log.reload()

        #expect(titles.asked == [["i1", "i3", "i9"]])
        #expect(
            log.entries.map { ActivityPage.what($0, in: log) } == [
                "2 items", "Reading list", "4 items", "Lisbon in May", "2 items", "5 items", "Item not on this Mac",
            ])
    }

    /// Every `resource_type` the server writes (`core/marfa-server/src/app`), none shown as its raw name.
    @Test(arguments: [
        ("app_vendor", "App maker"), ("blob", "File"), ("cloud_link", "Cloud link"), ("config", "Settings"),
        ("connector", "Connector"), ("connector_host", "Host"), ("edge", "Edge"), ("edge_type", "Edge type"),
        ("edges.bulk", "Edge"), ("export", "Export"), ("inbound_endpoint", "Inbound address"), ("instance", "Marfa"),
        ("item", "Item"), ("items.bulk", "Item"), ("items.bulk_action", "Bulk change"), ("items.trash", "Item"),
        ("items.trash_named", "Item"), ("key", "Key"), ("oauth_client", "App"), ("oauth_grant", "Sign-in"),
        ("owner", "Owner"), ("passkey", "Passkey"), ("plugin", "Plugin"), ("restore_archive", "Archive"),
        ("sign_in", "Sign-in"), ("source", "Source"), ("store", "File store"), ("transfer", "Transfer"),
        ("type", "Type"), ("url", "Web address"), ("webhook", "Webhook"), ("webhook_delivery", "Webhook delivery"),
    ])
    func activityHasWordsForEveryKindTheServerRecords(_ resource: String, _ shown: String) async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.path == "/audit"
                ? .ok("{\"data\":[\(entry("a1", action: "some.change", resource: resource))]}")
                : .refusal(404, "not_found")
        }
        defer { scripted.stop() }
        let log = AuditLogModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance))

        await log.reload()

        #expect(log.entries.map { ActivityPage.what($0, in: log) } == [shown])
    }

    @Test func theWordsWithANumberOrATimeAreFilled() {
        #expect(Words.activityKept(90) == "Kept for 90 days.")
        #expect(Words.jobDayTime("12 Dec", "04:00") == "12 Dec, 04:00")
        #expect(Words.unsentChanges(3) == "Stopped. 3 changes did not reach your Marfa.")
    }
}

private func entry(
    _ id: String, item: String? = nil, action: String = "item.update", resource: String = "item",
    id resourceID: String? = nil, details: String = "{}"
) -> String {
    let named = (item ?? resourceID).map { "\"\($0)\"" } ?? "null"
    return
        "{\"id\":\"\(id)\",\"created_at\":\"2026-12-12T09:14:00Z\",\"actor\":null,\"key_id\":null,\"action\":\"\(action)\","
        + "\"resource_type\":\"\(resource)\",\"resource_id\":\(named),\"client_ip\":null,\"details\":\(details)}"
}

private func edgeType(_ id: String, label: String) -> String {
    "{\"id\":\"\(id)\",\"label\":\"\(label)\",\"cardinality\":\"many_to_many\",\"from_type_constraints\":[],"
        + "\"to_type_constraints\":[],\"cascade_on_delete\":\"none\",\"shipped\":false,\"acyclic\":false,"
        + "\"flat\":false}"
}

/// Item titles from a fixed list, keeping each batch of IDs it is asked for.
private final class RecordingTitles: OwnerTitleSource {
    private let titles: [String: String]
    private let batches = Mutex<[[String]]>([])

    init(_ titles: [String: String]) { self.titles = titles }

    var asked: [[String]] { batches.withLock { $0 } }

    func titles(of ids: [String]) async throws -> [String: String] {
        batches.withLock { $0.append(ids) }
        return titles.filter { ids.contains($0.key) }
    }
}
