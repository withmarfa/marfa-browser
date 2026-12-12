import Foundation
import Marfa
import MarfaAPI
import Synchronization
import Testing

@testable import OwnerPages

private let instance = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"
private let restorePath = "/backups/\(instance)/backup-2026-12-12/restore"

private let backupsJSON =
    "{\"data\":[{\"name\":\"backup-2026-12-11\",\"instance_id\":\"\(instance)\","
    + "\"created_at\":\"2026-12-11T03:00:00Z\",\"size_bytes\":1024},"
    + "{\"name\":\"backup-2026-12-12\",\"instance_id\":\"\(instance)\","
    + "\"created_at\":\"2026-12-12T03:00:00Z\",\"size_bytes\":2048}]}"

private let reportJSON = "{\"imported\":4,\"duplicates\":120,\"blobs_imported\":2,\"secrets_to_set\":[\"OPENAI_KEY\"]}"

@MainActor
private func model(
    _ scripted: ScriptedMarfa, grants: any OwnerGrants = FixedGrants.everything,
    confirm: (@MainActor (UInt64) async throws(MarfaError) -> Void)? = nil
) throws -> BackupsModel {
    BackupsModel(
        context: OwnerContext(server: try scripted.server(), grants: grants, instanceID: instance, confirm: confirm))
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct BackupsModelTests {
    @Test func theNewestBackupIsListedFirst() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .ok(backupsJSON) }
        defer { scripted.stop() }
        let backups = try model(scripted)
        await backups.reload()
        #expect(backups.backups.map(\.name) == ["backup-2026-12-12", "backup-2026-12-11"])
    }

    @Test func aMarfaWithNowhereToPutBackupsReadsAsHoldingNone() async throws {
        let scripted = try await ScriptedMarfa.start { _ in
            .refusal(409, "no_backup_destination", "no backup destination is set")
        }
        defer { scripted.stop() }
        let backups = try model(scripted)
        await backups.reload()
        #expect(backups.load == .loaded)
        #expect(backups.backups.isEmpty)
    }

    @Test func aRestoreRunsOnlyOnceTheOwnerConfirmedAndShowsItsReport() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/backups"): .ok(backupsJSON)
            case ("POST", restorePath): .ok(reportJSON)
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let asked = Mutex(0)
        let backups = try model(scripted) { _ throws(MarfaError) in
            #expect(scripted.writes.isEmpty)
            asked.withLock { $0 += 1 }
        }
        await backups.reload()
        let backup = try #require(backups.backups.first)

        await backups.restore(backup, confirmingWith: nil)

        #expect(asked.withLock { $0 } == 1)
        #expect(scripted.writes.map(\.path) == [restorePath])
        let report = try #require(backups.restored)
        #expect(report.imported == 4)
        #expect(report.duplicates == 120)
        #expect(report.secretsToSet == ["OPENAI_KEY"])
        #expect(backups.problem == nil)
        #expect(backups.work == nil)

        backups.closeReport()
        #expect(backups.restored == nil)
    }

    @Test func anOwnerWhoDoesNotConfirmRestoresNothing() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.method == "GET" ? .ok(backupsJSON) : .ok(reportJSON)
        }
        defer { scripted.stop() }
        let backups = try model(scripted) { _ throws(MarfaError) in throw .canceled(message: "closed") }
        await backups.reload()
        let backup = try #require(backups.backups.first)

        await backups.restore(backup, confirmingWith: nil)

        #expect(scripted.writes.isEmpty)
        #expect(backups.problem == .notConfirmed)
        #expect(backups.restored == nil)
    }

    @Test func aKeyIsToldToSignInAndRestoresNothing() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.method == "GET" ? .ok(backupsJSON) : .ok(reportJSON)
        }
        defer { scripted.stop() }
        let backups = try model(scripted)
        await backups.reload()
        let backup = try #require(backups.backups.first)

        await backups.restore(backup, confirmingWith: nil)

        #expect(scripted.writes.isEmpty)
        #expect(backups.problem == .appSignInRequired)
    }

    @Test func aRefusedRestoreSaysWhyAndChangesNothingShown() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/backups"): .ok(backupsJSON)
            case ("POST", restorePath): .refusal(409, "backup_files_missing", "files are missing")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let backups = try model(scripted) { _ throws(MarfaError) in }
        await backups.reload()
        let before = backups.backups
        let backup = try #require(before.first)

        await backups.restore(backup, confirmingWith: nil)

        #expect(scripted.writes.map(\.path) == [restorePath])
        #expect(backups.problem != nil)
        #expect(backups.problem?.message.isEmpty == false)
        #expect(backups.restored == nil)
        #expect(backups.backups == before)
        #expect(backups.work == nil)
    }

    @Test func backUpNowSendsOneBackupAndReadsTheListAgain() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/backups"): .ok(backupsJSON)
            case ("POST", "/backups"):
                .ok(
                    "{\"outcome\":\"taken\",\"backup\":{\"name\":\"backup-2026-12-12\",\"instance_id\":\"\(instance)\","
                        + "\"created_at\":\"2026-12-12T03:00:00Z\",\"size_bytes\":2048},\"sent_bytes\":2048,"
                        + "\"blobs_lost\":[]}")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let backups = try model(scripted)

        await backups.backUpNow()

        #expect(scripted.writes.map(\.path) == ["/backups"])
        #expect(backups.lastRun?.backup.name == "backup-2026-12-12")
        #expect(backups.backups.count == 2)
    }

    @Test func withoutThePermissionNothingIsSent() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .ok(backupsJSON) }
        defer { scripted.stop() }
        let lacking = FixedGrants([.instanceRead])
        let backups = try model(scripted, grants: lacking) { _ throws(MarfaError) in }
        #expect(!backups.canManage)
        #expect(backups.allowance.missing == .backupsManage)

        await backups.reload()
        await backups.backUpNow()
        await backups.restoreArchive(from: URL(filePath: "/nowhere.tar"), confirmingWith: nil)

        #expect(scripted.requests.isEmpty)
        let tip = Words.permissionNotAllowedTo(Words.allowedTo(.backupsManage))
        #expect(OwnerWriteGate.blockedTip(for: .open, needs: [.backupsManage], grants: lacking) == tip)
        #expect(OwnerWriteGate.blockedTip(for: .open, needs: [.backupsManage], grants: FixedGrants.everything) == nil)
        let config = Words.permissionNotAllowedTo(Words.allowedTo(.configManage))
        #expect(OwnerWriteGate.blockedTip(for: .open, needs: [.configManage], grants: lacking) == config)
    }
}
