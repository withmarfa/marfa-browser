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

/// A secret and a plain text setting that span lines, and one that does not.
private func settingsJSON(keySet: Bool) -> String {
    """
    {"plugin":"github","missing":[],"settings":[
     {"name":"key","label":"Private key","kind":"text","required":true,"secret":true,"multiline":true,"set":\(keySet),"value":null,"default":null},
     {"name":"notes","label":"Notes","kind":"text","required":false,"secret":false,"multiline":true,"set":true,"value":"one\\ntwo","default":null},
     {"name":"owner","label":"Owner","kind":"text","required":false,"secret":false,"set":true,"value":"marfa","default":null}]}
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
        #expect(settings.map(\.isMultiline) == [true, true, false])
        #expect(settings.map(\.isSecret) == [true, false, false])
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

    @Test func aMultilineSecretKeepsItsInnerLinesButNotThePasteWhitespaceAroundThem() async throws {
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
        connector.draft.secrets["key"] = "\n-----BEGIN KEY-----\nabc\n\ndef\n-----END KEY-----\n\n"

        #expect(await connector.saveSecret("key"))

        let sent = try #require(scripted.writes.first?.json?["key"] as? String)
        #expect(sameBytes(sent, "-----BEGIN KEY-----\nabc\n\ndef\n-----END KEY-----"))
        #expect(connector.draft.secrets.isEmpty)
    }

    @Test func aMultilineSecretIsClearedWhenTheSaveFails() async throws {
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
        connector.draft.secrets["key"] = "-----BEGIN KEY-----\nabc\n-----END KEY-----"
        connector.draft.values["notes"] = "kept\nas typed"

        #expect(!(await connector.saveSecret("key")))

        #expect(connector.draft.secrets.isEmpty)
        #expect(connector.secretsToEnterAgain == ["key"])
        #expect(connector.draft.values["notes"] == "kept\nas typed")
        var held = ""
        dump(connector, to: &held)
        #expect(!held.contains("BEGIN KEY"))
    }
}
