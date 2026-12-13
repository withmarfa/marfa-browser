import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import TestSupport
import Testing

@testable import OwnerPages

private let instance = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"
private let control =
    "{\"plugin\":\"github\",\"source\":\"github\",\"host\":null,\"registration\":null,\"paused\":false,\"mapping_version\":3,\"rewrites\":0,\"previews\":0,\"run_every_minutes\":15,\"run_every_minutes_default\":15,\"run_every_minutes_set\":null}"

/// A secret and a plain text setting that span lines, and a plain and a secret one that do not.
private func settingsJSON(keySet: Bool) -> String {
    """
    {"plugin":"github","missing":[],"settings":[
     {"name":"key","label":"Private key","kind":"text","required":true,"secret":true,"multiline":true,"set":\(keySet),"value":null,"default":null},
     {"name":"notes","label":"Notes","kind":"text","required":false,"secret":false,"multiline":true,"set":true,"value":"one\\ntwo","default":null},
     {"name":"owner","label":"Owner","kind":"text","required":false,"secret":false,"set":true,"value":"marfa","default":null},
     {"name":"token","label":"Token","kind":"text","required":false,"secret":true,"set":false,"value":null,"default":null}]}
    """
}

@MainActor
private func model(_ scripted: ScriptedMarfa) throws -> ConnectorModel {
    ConnectorModel(
        context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance),
        plugin: "github")
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct MultilineSettingTests {
    @Test func aSettingKnowsWhetherItSpansLines() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/settings"): .ok(settingsJSON(keySet: false))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()

        let settings = try #require(connector.settings?.settings)
        #expect(settings.map(\.isMultiline) == [true, true, false, false])
        #expect(settings.map(\.isSecret) == [true, false, false, true])
    }

    @Test func aMultilineTextSettingIsSavedWithItsLineBreaksByteForByte() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/settings"): .ok(settingsJSON(keySet: true))
            case ("PATCH", "/plugins/github/connector/settings"): .ok(settingsJSON(keySet: true))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()
        let typed = "\n  first\r\n\tsecond  \n\nthe caf\u{65}\u{301} line\n\n"
        connector.draft.values["notes"] = typed

        #expect(await connector.saveSettings())

        let sent = try #require(scripted.writes.first?.json?["notes"] as? String)
        #expect(sameBytes(sent, typed))
        #expect(connector.draft.isEmpty)
    }

    @Test func leavingAMultilineSettingSendsOnlyThatSetting() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/settings"): .ok(settingsJSON(keySet: false))
            case ("PATCH", "/plugins/github/connector/settings"): .ok(settingsJSON(keySet: false))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()
        connector.draft.values["notes"] = "say \"hi\" -- twice\n"
        connector.draft.values["owner"] = "typed, not yet left"
        connector.draft.secrets["token"] = "typed in another row"

        #expect(await connector.saveSetting("notes"))

        let sent = try #require(scripted.writes.first?.json)
        #expect(Set(sent.keys) == ["notes"])
        #expect(sameBytes(sent["notes"] as? String, "say \"hi\" -- twice\n"))
        #expect(connector.draft.values == ["owner": "typed, not yet left"])
        #expect(connector.draft.secrets == ["token": "typed in another row"])
        #expect(scripted.writes.count == 1)
    }

    @Test func aRefusedMultilineSettingKeepsItsTextAndLeavesTheSecretsAlone() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/settings"): .ok(settingsJSON(keySet: false))
            case ("PATCH", "/plugins/github/connector/settings"): .refusal(500, "server_error", "no")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()
        connector.draft.values["notes"] = "kept\nas typed"
        connector.draft.secrets["token"] = "typed in another row"

        #expect(!(await connector.saveSetting("notes")))

        #expect(connector.draft.values["notes"] == "kept\nas typed")
        #expect(connector.draft.secrets == ["token": "typed in another row"])
        #expect(connector.secretsToEnterAgain.isEmpty)
    }

    @Test func aPastedMultilineSecretKeepsItsInnerLinesButNotThePasteWhitespaceAroundThem() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/settings"): .ok(settingsJSON(keySet: false))
            case ("PATCH", "/plugins/github/connector/settings"): .ok(settingsJSON(keySet: true))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()
        connector.draft.values["notes"] = "unsent"
        connector.draft.secrets["token"] = "typed in another row"

        #expect(await connector.sendSecret("key", text: "\n-----BEGIN KEY-----\nabc\n\ndef\n-----END KEY-----\n\n"))

        let sent = try #require(scripted.writes.first?.json)
        #expect(Set(sent.keys) == ["key"])
        #expect(sameBytes(sent["key"] as? String, "-----BEGIN KEY-----\nabc\n\ndef\n-----END KEY-----"))
        #expect(connector.draft.values == ["notes": "unsent"])
        #expect(connector.draft.secrets == ["token": "typed in another row"])
    }

    @Test func aPastedSecretIsNotKeptWhenTheSaveFails() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/settings"): .ok(settingsJSON(keySet: false))
            case ("PATCH", "/plugins/github/connector/settings"): .refusal(500, "server_error", "no")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()

        #expect(!(await connector.sendSecret("key", text: "-----BEGIN KEY-----\nabc\n-----END KEY-----")))

        #expect(connector.draft.isEmpty)
        #expect(connector.secretsToEnterAgain == ["key"])
        var held = ""
        dump(connector, to: &held)
        #expect(!held.contains("BEGIN KEY"))
    }

    @Test func aPastedSecretOfOnlyWhitespaceSendsNothing() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/settings"): .ok(settingsJSON(keySet: false))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()

        #expect(!(await connector.sendSecret("key", text: " \n\t\n")))

        #expect(scripted.writes.isEmpty)
        #expect(connector.settingProblems["key"] == Words.secretNothingEntered.string)
    }

    @Test func aChosenKeyFileIsReadAsTextAndSentWithoutBeingKept() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/settings"): .ok(settingsJSON(keySet: false))
            case ("PATCH", "/plugins/github/connector/settings"): .ok(settingsJSON(keySet: true))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()
        let file = try keyFile(Data("-----BEGIN KEY-----\r\nabc\r\n-----END KEY-----\r\n".utf8))
        defer { try? FileManager.default.removeItem(at: file) }

        #expect(await connector.sendSecret("key", fileAt: file))

        let sent = try #require(scripted.writes.first?.json?["key"] as? String)
        #expect(sameBytes(sent, "-----BEGIN KEY-----\r\nabc\r\n-----END KEY-----"))
        #expect(connector.draft.isEmpty)
    }

    @Test func aChosenFileThatIsNotTextSendsNothing() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/settings"): .ok(settingsJSON(keySet: false))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()
        let file = try keyFile(Data([0xFF, 0xFE, 0x00, 0x80, 0xC3, 0x28]))
        defer { try? FileManager.default.removeItem(at: file) }

        #expect(!(await connector.sendSecret("key", fileAt: file)))
        #expect(connector.settingProblems["key"] == Words.secretFileNotText.string)

        let missing = file.deletingLastPathComponent().appending(path: "absent-\(UUID().uuidString).pem")
        #expect(!(await connector.sendSecret("key", fileAt: missing)))
        #expect(connector.settingProblems["key"] == Words.secretFileUnreadable.string)
        #expect(scripted.writes.isEmpty)
        #expect(connector.draft.isEmpty)
    }

    @Test func aChosenFileThatCannotBeAKeySendsNothing() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/settings"): .ok(settingsJSON(keySet: false))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()

        let tooManyBytes = try keyFile(Data(repeating: UInt8(ascii: "a"), count: 4 * 65536 + 1))
        let tooManyCharacters = try keyFile(Data(String(repeating: "a", count: 65537).utf8))
        let withNul = try keyFile(Data("-----BEGIN KEY-----\0abc\n-----END KEY-----".utf8))
        let empty = try keyFile(Data())
        let folder = FileManager.default.temporaryDirectory
        defer {
            for file in [tooManyBytes, tooManyCharacters, withNul, empty] {
                try? FileManager.default.removeItem(at: file)
            }
        }

        for (file, problem) in [
            (tooManyBytes, Words.secretFileTooLarge), (tooManyCharacters, Words.secretFileTooLarge),
            (withNul, Words.secretFileNotText), (empty, Words.secretNothingEntered),
            (folder, Words.secretFileUnreadable),
        ] {
            #expect(!(await connector.sendSecret("key", fileAt: file)))
            #expect(connector.settingProblems["key"] == problem.string)
        }
        #expect(scripted.writes.isEmpty)
        #expect(connector.draft.isEmpty)
    }

    @Test func aFileOfTheLongestValueIsSent() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/settings"): .ok(settingsJSON(keySet: false))
            case ("PATCH", "/plugins/github/connector/settings"): .ok(settingsJSON(keySet: true))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()
        let file = try keyFile(Data(String(repeating: "é", count: 65536).utf8))
        defer { try? FileManager.default.removeItem(at: file) }

        #expect(await connector.sendSecret("key", fileAt: file))
    }

    @Test func aFileIsNotReadWithoutThePermissionToChangeSettings() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let connector = ConnectorModel(
            context: OwnerContext(
                server: try scripted.server(), grants: FixedGrants([.instanceRead]), instanceID: instance),
            plugin: "github")
        let missing = FileManager.default.temporaryDirectory.appending(path: "absent-\(UUID().uuidString).pem")

        #expect(!(await connector.sendSecret("key", fileAt: missing)))

        #expect(connector.problem == .notPermitted(InstancePermission.connectorsManage.rawValue))
        #expect(connector.settingProblems["key"] == nil)
    }
}

private func keyFile(_ data: Data) throws -> URL {
    let file = FileManager.default.temporaryDirectory.appending(path: "multiline-\(UUID().uuidString).pem")
    try data.write(to: file)
    return file
}
