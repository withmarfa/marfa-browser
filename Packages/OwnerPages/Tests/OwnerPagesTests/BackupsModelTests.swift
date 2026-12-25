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

/// A gzip of a file list that names two files, both carried.
private let wholeList = "H4sIAAAAAAAA/6tWykgszlCyUirOSDQyNbNKpBAo6SgVlySWpAJNTE4sKspMTVGq5apGsySZQoDVEgBMmFnbygAAAA=="

/// A gzip of a file list that names three files, one of them lost.
private let lackingList =
    "H4sIAAAAAAAA/6tWykgszlCyUirOSDQyNbNKpBAo6SgVlySWpAJNTE4sKspMTVGq5apGsySJQoBkSU5+cQkWG5IpBFi9AQCViT9ILAEAAA=="

/// A tar of a manifest and a file list, as the Marfa's export writes one.
private func archive(fileList: String) throws -> Data {
    func entry(_ name: String, _ content: Data) -> Data {
        var header = Data(count: 512)
        header.replaceSubrange(0..<name.utf8.count, with: Data(name.utf8))
        let size = String(content.count, radix: 8)
        let field = String(repeating: "0", count: 11 - size.count) + size + "\0"
        header.replaceSubrange(124..<136, with: Data(field.utf8))
        return header + content + Data(count: (512 - content.count % 512) % 512)
    }
    let list = try #require(Data(base64Encoded: fileList))
    return entry("manifest.json", Data("{}".utf8)) + entry("files.ndjson.gz", list) + Data(count: 1024)
}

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
        #expect(backups.hasNoDestination)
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

private let otherInstance = "01a1011b-0000-7000-8000-000000000002"

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct BackupsPageLogicTests {
    @Test func anotherMarfasBackupIsMarkedAndItsRestoreAlertSaysSo() async throws {
        let list =
            "{\"data\":[{\"name\":\"mine\",\"instance_id\":\"\(instance.uppercased())\","
            + "\"created_at\":\"2026-12-12T03:00:00Z\",\"size_bytes\":1},"
            + "{\"name\":\"theirs\",\"instance_id\":\"\(otherInstance)\","
            + "\"created_at\":\"2026-12-11T03:00:00Z\",\"size_bytes\":1}]}"
        let scripted = try await ScriptedMarfa.start { _ in .ok(list) }
        defer { scripted.stop() }
        let backups = try model(scripted)
        await backups.reload()
        let mine = try #require(backups.backups.first { $0.name == "mine" })
        let theirs = try #require(backups.backups.first { $0.name == "theirs" })

        #expect(!backups.isFromAnotherMarfa(mine))
        #expect(backups.isFromAnotherMarfa(theirs))
        #expect(BackupsPage.restoreMessage(for: mine, in: backups) == Words.backupsRestoreMessage.string)
        #expect(
            BackupsPage.restoreMessage(for: theirs, in: backups) == Words.backupsRestoreFromAnotherMessage.string)
        #expect(Words.backupsFromAnother.string == "From another Marfa")

        let unknown = BackupsModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything))
        #expect(!unknown.isFromAnotherMarfa(theirs), "With this Marfa's ID unknown, no backup is marked.")
    }

    @Test func theRestoreAlertsSayWhatTheDocsSay() {
        let backup = Words.backupsRestoreMessage.string
        let archive = Words.backupsRestoreArchiveMessage.string
        #expect(backup.hasPrefix("The restore adds what this Marfa lacks, such as items removed for good"))
        #expect(archive.hasPrefix("The restore adds what this Marfa lacks from the archive, such as"))
        for message in [backup, archive, Words.backupsRestoreFromAnotherMessage.string] {
            #expect(message.contains("It changes and removes nothing this Marfa holds now."))
            #expect(message.contains("Other changes wait until it finishes."))
            #expect(message.hasSuffix("You’ll confirm it’s you first."))
        }
        #expect(
            Words.backupsExportDetail.string
                == "Your items with their history, the bin, links, tables, types, plugins, settings and files, as one file you keep. It holds no key, app, sign-in, webhook or secret."
        )
        #expect(
            Words.backupsEmptyDetail.string
                == "Marfa backs up on its schedule when anything changed, or now if you ask.")
    }

    @Test func theReportSaysWhatToReadAfterTheRestore() async throws {
        let report =
            "{\"imported\":1,\"types_without_writer\":[\"user.note\"],\"previous_instance\":{\"instance_id\":"
            + "\"\(otherInstance)\",\"destination\":\"folder\",\"kept_by_previous_instance\":[\"backups/x\"],"
            + "\"message\":\"Delete backups/x only once the old Marfa no longer runs.\"}}"
        let scripted = try await ScriptedMarfa.start { request in
            request.method == "GET" ? .ok(backupsJSON) : .ok(report)
        }
        defer { scripted.stop() }
        let backups = try model(scripted) { _ throws(MarfaError) in }
        await backups.reload()
        await backups.restore(try #require(backups.backups.first), confirmingWith: nil)

        let notes = RestoreReportSheet.notes(of: try #require(backups.restored))
        #expect(
            notes.map(\.words) == [Words.backupsReportTypesWithoutWriter.string, Words.backupsReportPrevious.string])
        #expect(notes.first?.lines == ["user.note"])
        #expect(notes.last?.lines == ["Delete backups/x only once the old Marfa no longer runs."])
    }

    @Test func anArchiveThatLacksFilesIsKeptApartAndSaidSo() async throws {
        let tar = try archive(fileList: lackingList)
        let scripted = try await ScriptedMarfa.start { request in
            request.path == "/export" ? .file(tar) : .ok(backupsJSON)
        }
        defer { scripted.stop() }
        let backups = try model(scripted)
        let folder = FileManager.default.temporaryDirectory.appending(path: "backups-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let wanted = folder.appending(path: "a.tar")

        await backups.exportArchive(to: wanted)

        #expect(backups.exported == nil, "An archive that lacks files is not shown as saved.")
        let kept = try #require(backups.keptApart)
        #expect(kept.missing == 1)
        #expect(kept.wanted == wanted)
        #expect(kept.keptAt != wanted)
        #expect(FileManager.default.fileExists(atPath: kept.keptAt.path(percentEncoded: false)))
        #expect(!FileManager.default.fileExists(atPath: wanted.path(percentEncoded: false)))
        #expect(Words.archiveKeptApart(kept).contains("1 file"))
    }

    @Test func anArchiveWhoseFileListCannotBeReadIsKeptApartToo() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.path == "/export" ? .file(Data(count: 1024)) : .ok(backupsJSON)
        }
        defer { scripted.stop() }
        let backups = try model(scripted)
        let folder = FileManager.default.temporaryDirectory.appending(path: "backups-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        await backups.exportArchive(to: folder.appending(path: "a.tar"))

        #expect(backups.exported == nil)
        #expect(try #require(backups.keptApart).missing == nil)
    }

    /// An export with no file list says nothing of a file it lacks, so it counts as saved.
    @Test func anExportWithNoFileListCountsAsSaved() {
        let place = URL(filePath: "/a.tar")
        #expect(ArchiveKeptApart(.noFileList, wanted: place, keptAt: place) == nil)
    }

    @Test func aWholeArchiveIsSavedWhereTheOwnerChose() async throws {
        let tar = try archive(fileList: wholeList)
        let scripted = try await ScriptedMarfa.start { request in
            request.path == "/export" ? .file(tar) : .ok(backupsJSON)
        }
        defer { scripted.stop() }
        let backups = try model(scripted)
        let folder = FileManager.default.temporaryDirectory.appending(path: "backups-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let wanted = folder.appending(path: "a.tar")

        await backups.exportArchive(to: wanted)

        #expect(backups.keptApart == nil)
        let saved = try #require(backups.exported)
        #expect(saved.file == wanted)
        #expect(saved.bytes == Int64(tar.count))
        #expect(FileManager.default.fileExists(atPath: wanted.path(percentEncoded: false)))
    }

    @Test func aRefusalIsHeldForTheActItBelongsTo() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/backups"): .ok(backupsJSON)
            case ("GET", "/export"): .refusal(507, "insufficient_storage", "the disk is full")
            default: .refusal(409, "backup_files_missing", "files are missing")
            }
        }
        defer { scripted.stop() }
        let backups = try model(scripted) { _ throws(MarfaError) in }
        await backups.reload()
        let folder = FileManager.default.temporaryDirectory.appending(path: "backups-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        await backups.exportArchive(to: folder.appending(path: "a.tar"))
        #expect(backups.problem(of: .exporting) != nil)
        #expect(backups.problem(of: .backingUp) == nil)
        #expect(backups.problem(of: .restoringArchive) == nil)

        let backup = try #require(backups.backups.first)
        await backups.restore(backup, confirmingWith: nil)
        #expect(backups.problem(of: .exporting) == nil, "A new act clears the last one's refusal.")
        #expect(backups.problem(of: .restoring(backup.name))?.message.isEmpty == false)
    }

    @Test func settingsThatDoNotReadShowTheFailureAndLeaveBackUpNowOn() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(500, "internal", "broken") }
        defer { scripted.stop() }
        let settings = SettingsModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance))
        await settings.reload()

        let place = BackupPlace.of(settings)
        guard case .notKnown(let failure) = place else {
            Issue.record("Settings that did not read must not read as nowhere: \(place)")
            return
        }
        #expect(failure != nil)
        #expect(place.allowsBackUpNow)
        #expect(!BackupPlace.nowhere.allowsBackUpNow)
        #expect(BackupPlace.set(.folder("/x")).allowsBackUpNow)

        let lacking = SettingsModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants([.backupsManage])))
        #expect(BackupPlace.of(lacking) == .notKnown(.notPermitted(InstancePermission.configManage.rawValue)))
    }
}
