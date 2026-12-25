import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import Synchronization
import TestSupport
import Testing

@testable import OwnerPages

private let control =
    "{\"plugin\":\"github\",\"source\":\"github\",\"host\":null,\"registration\":null,\"paused\":false,\"mapping_version\":3,\"rewrites\":0,\"previews\":0,\"run_every_minutes\":15,\"run_every_minutes_default\":15,\"run_every_minutes_set\":null}"

/// A Marfa that keeps a connector's settings, takes a value or `null` for each as the server does, and refuses the empty
/// text it refuses.
final class SettingsMarfa: Sendable {
    private struct Setting {
        var name: String
        var kind = "text"
        var isRequired = false
        var isSecret = false
        var value: String?
        var defaultValue: String?
    }

    private let settings = Mutex([
        Setting(name: "token", isRequired: true, isSecret: true, value: "\"held\""),
        Setting(name: "owner", isRequired: true, value: "\"marfa\""),
        Setting(name: "notes", value: "\"mine\"", defaultValue: "\"theirs\""),
        Setting(name: "limit", kind: "number", value: "10", defaultValue: "50"),
    ])
    /// Why the next change is refused, or `nil` when it is taken.
    let refusal = Mutex<ScriptedMarfa.Reply?>(nil)
    /// The body of every change taken, in the order the Marfa made them.
    let made = Mutex<[String]>([])

    func answer(_ request: ScriptedMarfa.Request) -> ScriptedMarfa.Reply {
        switch (request.method, request.path) {
        case ("GET", "/plugins/github/connector"): return .ok(control)
        case ("GET", "/plugins/github/connector/settings"): return .ok(json)
        case ("GET", "/plugins/github/connector/sign-in"):
            let isHeld = settings.withLock { $0.contains { $0.name == "token" && $0.value != nil } }
            return .ok("{\"plugin\":\"github\",\"id\":null,\"status\":\"\(isHeld ? "signed_in" : "none")\"}")
        case ("PATCH", "/plugins/github/connector/settings"):
            if let refusal = refusal.withLock({ $0 }) { return refusal }
            for (name, value) in request.json ?? [:] {
                if (value as? String)?.isEmpty == true { return .refusal(400, "validation_error", "\(name) is empty") }
                settings.withLock { settings in
                    guard let index = settings.firstIndex(where: { $0.name == name }) else { return }
                    settings[index].value =
                        value is NSNull ? nil : (value as? String).map { "\"\($0)\"" } ?? "\(value)"
                }
            }
            made.withLock { $0.append(request.text) }
            return .ok(json)
        default: return .refusal(404, "not_found")
        }
    }

    private var json: String {
        settings.withLock { settings in
            let missing = settings.filter { $0.isRequired && $0.value == nil && $0.defaultValue == nil }
            let entries = settings.map { setting in
                let value = setting.isSecret ? nil : setting.value ?? setting.defaultValue
                return """
                    {"name":"\(setting.name)","label":"\(setting.name)","kind":"\(setting.kind)","required":\(setting.isRequired),\
                    "secret":\(setting.isSecret),"set":\(setting.value != nil),"value":\(value ?? "null"),\
                    "default":\(setting.defaultValue ?? "null")}
                    """
            }
            return """
                {"plugin":"github","missing":[\(missing.map { "\"\($0.name)\"" }.joined(separator: ","))],\
                "settings":[\(entries.joined(separator: ","))]}
                """
        }
    }
}

/// A setting going back to its default, and a secret removed.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct ConnectorSettingRemovalTests {
    private let marfa = SettingsMarfa()

    private func open(grants: any OwnerGrants = FixedGrants.everything) async throws -> (ConnectorModel, ScriptedMarfa)
    {
        let marfa = marfa
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        let connector = ConnectorModel(
            context: OwnerContext(
                server: try scripted.server(), grants: grants, instanceID: "01a1011b-b5e5-7be6-8f3b-77492475b5a4"),
            plugin: "github")
        await connector.reload()
        return (connector, scripted)
    }

    private func setting(_ name: String, _ connector: ConnectorModel) throws -> ConnectorSetting {
        try #require(connector.settings?.settings.first { $0.name == name })
    }

    private func state(_ name: String, _ connector: ConnectorModel) -> ConnectorSetting.State? {
        try? setting(name, connector).state
    }

    @Test(arguments: [ConnectorSetting.Kind.text, .number, .other("date")])
    func emptyTextGoesBackToTheDefault(kind: ConnectorSetting.Kind) {
        #expect(ConnectorModel.change("", kind: kind) == .remove)
        #expect(ConnectorModel.change(" ", kind: kind) == .text(" "), "A space is a value, for the Marfa to judge.")
    }

    @Test func aChoiceOfEmptyTextIsAChoice() {
        #expect(ConnectorModel.change("", kind: .choice(["", "newest"])) == .text(""))
    }

    @Test func anEmptiedFieldGoesBackToItsDefaultAsItIsLeft() async throws {
        let (connector, scripted) = try await open()
        defer { scripted.stop() }
        #expect(try !connector.showsDefault(setting("limit", connector)))
        connector.draft.values["limit"] = ""

        #expect(await connector.saveSetting("limit"))

        #expect(scripted.writes.map(\.text) == ["{\"limit\":null}"])
        #expect(state("limit", connector) == .plain(value: .integer(50), defaultValue: .integer(50), isSet: false))
        #expect(!connector.hasUnsavedDraft)
        #expect(try connector.showsDefault(setting("limit", connector)))
        connector.draft.values["limit"] = "5"
        #expect(try !connector.showsDefault(setting("limit", connector)), "The field shows what was typed.")
    }

    @Test func aSaveOfSeveralFieldsSendsTheEmptiedOnesWithTheRest() async throws {
        let (connector, scripted) = try await open()
        defer { scripted.stop() }
        connector.draft.values = ["notes": "", "limit": "20", "owner": ""]
        connector.draft.secrets["token"] = "typed"

        #expect(await connector.saveSettings())

        let sent = try #require(scripted.writes.first?.json)
        #expect(scripted.writes.count == 1)
        #expect(sent.keys.sorted() == ["limit", "notes", "owner", "token"])
        #expect(sent["notes"] is NSNull)
        #expect(sent["owner"] is NSNull)
        #expect(sent["limit"] as? Int == 20)
        #expect(connector.missing == ["owner"], "A required setting with no value is missing again.")
        #expect(!connector.hasUnsavedDraft)
    }

    @Test func anEmptiedFieldStaysEmptyWhenTheMarfaRefuses() async throws {
        let (connector, scripted) = try await open()
        defer { scripted.stop() }
        marfa.refusal.withLock { $0 = .refusal(500, "internal_error") }
        connector.draft.values["notes"] = ""

        #expect(await connector.saveSetting("notes") == false)

        #expect(connector.draft.values == ["notes": ""])
        #expect(connector.problem != nil)
    }

    @Test func aFieldThatHandsBackWhatItShowsHoldsNoChange() async throws {
        let (connector, scripted) = try await open()
        defer { scripted.stop() }

        connector.typeDraft("10", for: "limit", holding: "10")
        #expect(!connector.hasUnsavedDraft)

        connector.typeDraft("1", for: "limit", holding: "10")
        connector.typeDraft("10", for: "limit", holding: "10")
        #expect(connector.draft.values == ["limit": "10"], "Text typed after other text is kept, whatever it is.")
    }

    @Test func useDefaultSendsOnlyThatSettingAndDropsWhatWasTypedForIt() async throws {
        let (connector, scripted) = try await open()
        defer { scripted.stop() }
        connector.draft.values = ["limit": "99", "notes": "typed"]
        connector.draft.secrets["token"] = "typed"

        await connector.removeSetting("limit")

        #expect(scripted.writes.map(\.text) == ["{\"limit\":null}"])
        #expect(state("limit", connector) == .plain(value: .integer(50), defaultValue: .integer(50), isSet: false))
        #expect(connector.draft.values == ["notes": "typed"])
        #expect(connector.draft.secrets == ["token": "typed"])

        #expect(await connector.saveDraft() == nil)
        #expect(scripted.writes.last?.json?.keys.sorted() == ["notes", "token"], "A quit doesn't put the text back.")
    }

    @Test func aRefusedRemovalSaysWhyUnderTheRowAndLeavesTheValue() async throws {
        let (connector, scripted) = try await open()
        defer { scripted.stop() }
        marfa.refusal.withLock { $0 = .refusal(400, "validation_error", "limit cannot change now") }
        connector.draft.values["limit"] = "99"

        await connector.removeSetting("limit")

        #expect(connector.settingProblems == ["limit": "limit cannot change now"])
        #expect(connector.problem == nil)
        #expect(state("limit", connector) == .plain(value: .integer(10), defaultValue: .integer(50), isSet: true))
        #expect(!connector.hasUnsavedDraft, "The field shows the Marfa's value again.")
    }

    @Test func aRemovedSecretIsGoneAndItsSignInIsReadAgain() async throws {
        let (connector, scripted) = try await open()
        defer { scripted.stop() }
        #expect(connector.signIn?.state == .signedIn)
        connector.draft.secrets["token"] = "typed"
        marfa.refusal.withLock { $0 = .refusal(500, "internal_error") }
        #expect(await connector.saveSettings() == false)
        #expect(connector.secretsToEnterAgain == ["token"])
        marfa.refusal.withLock { $0 = nil }

        await connector.removeSetting("token")

        #expect(scripted.writes.last?.text == "{\"token\":null}")
        #expect(state("token", connector) == .secret(.unset))
        #expect(connector.missing == ["token"])
        #expect(connector.secretsToEnterAgain.isEmpty)
        #expect(connector.signIn?.state == .notStarted)
    }

    @Test func aRemovalWithoutThePermissionSendsNothing() async throws {
        let (connector, scripted) = try await open(grants: FixedGrants([.instanceRead]))
        defer { scripted.stop() }

        await connector.removeSetting("token")

        #expect(scripted.requests.isEmpty)
    }
}
