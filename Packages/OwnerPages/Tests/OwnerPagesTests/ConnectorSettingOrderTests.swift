import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import Synchronization
import TestSupport
import Testing

@testable import OwnerPages

/// The changes to one connector's settings reaching the Marfa one after another, in the order the owner made them.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct ConnectorSettingOrderTests {
    /// Each way the page changes a setting.
    enum Path: CaseIterable, Sendable {
        case choice, useDefault, field, save, secret, bridgeKey, clearSecret, quit

        @MainActor func change(_ connector: ConnectorModel, to value: String) async {
            switch self {
            case .choice: await connector.changeSetting("limit", to: value)
            case .useDefault: await connector.removeSetting("limit")
            case .field:
                connector.draft.values["limit"] = value
                await connector.saveSetting("limit")
            case .save:
                connector.draft.values["limit"] = value
                await connector.saveSettings()
            case .secret: await connector.sendSecret("token", text: value)
            case .bridgeKey:
                _ = await connector.storeBridgeKey(
                    value, port: 9, keySetting: "token", portSetting: "limit", defaultPort: 50)
            case .clearSecret: _ = await connector.clearSecret("token")
            case .quit:
                connector.draft.values["limit"] = value
                _ = await connector.saveDraft()
            }
        }
    }

    private let marfa = SettingsMarfa()
    /// Holds up the first change on its way to the Marfa, until the test opens it.
    private let first = BlockingGate()

    /// The Marfa, which refuses the change of the limit to `refused`.
    private func start(refusing refused: Int? = nil) async throws -> ScriptedMarfa {
        let (marfa, first) = (marfa, first)
        return try await ScriptedMarfa.start { request in
            if request.method == "PATCH", first.arrivals == 0 { first.hold() }
            if let refused, request.json?["limit"] as? Int == refused {
                return .refusal(400, "validation_error", "limit is too low")
            }
            return marfa.answer(request)
        }
    }

    private func context(_ scripted: ScriptedMarfa, unsaved: UnsavedText? = nil) throws -> OwnerContext {
        OwnerContext(
            server: try scripted.server(), grants: FixedGrants.everything,
            instanceID: "01a1011b-b5e5-7be6-8f3b-77492475b5a4", unsaved: unsaved)
    }

    /// Changes the limit to 20 with a switch, and returns once that change is held up.
    private func changeHeldUp(_ connector: ConnectorModel) async throws -> Task<Void, Never> {
        let change = Task { await connector.changeSetting("limit", to: "20") }
        try await reach { first.arrivals == 1 }
        return change
    }

    private func limit(_ connector: ConnectorModel) -> ConnectorSetting.State? {
        connector.settings?.settings.first { $0.name == "limit" }?.state
    }

    private func held(_ value: Int) -> ConnectorSetting.State {
        .plain(value: .integer(Int64(value)), defaultValue: .integer(50), isSet: true)
    }

    @Test(arguments: Path.allCases.map { ($0, Path.choice) } + Path.allCases.dropFirst().map { (Path.choice, $0) })
    func aChangeIsSentOnceTheOneBeforeItIsAnswered(earlier: Path, later: Path) async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        defer { first.open() }
        let connector = ConnectorModel(context: try context(scripted), plugin: "github")
        await connector.reload()

        let changing = Task { await earlier.change(connector, to: "20") }
        try await reach { first.arrivals == 1 }
        let next = Task { await later.change(connector, to: "30") }

        #expect(!(await eventually(timeout: .milliseconds(200)) { scripted.writes.count > 1 }))
        first.open()
        await changing.value
        await next.value
        #expect(scripted.writes.count == 2)
        #expect(marfa.made.withLock { $0 } == scripted.writes.map(\.text))
    }

    @Test func theLastOfSeveralQuickChangesStands() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        defer { first.open() }
        let connector = ConnectorModel(context: try context(scripted), plugin: "github")
        await connector.reload()

        let changing = try await changeHeldUp(connector)
        let later = ["30", "40"].map { value in Task { await connector.changeSetting("limit", to: value) } }
        #expect(!(await eventually(timeout: .milliseconds(200)) { scripted.writes.count > 1 }))
        first.open()
        await changing.value
        for change in later { await change.value }

        #expect(marfa.made.withLock { $0 } == ["{\"limit\":20}", "{\"limit\":30}", "{\"limit\":40}"])
        #expect(limit(connector) == held(40))
        #expect(connector.choosing.isEmpty)
    }

    @Test func aRefusalGoesOnceALaterChangeOfTheSettingIsTaken() async throws {
        let scripted = try await start(refusing: 20)
        defer { scripted.stop() }
        defer { first.open() }
        let connector = ConnectorModel(context: try context(scripted), plugin: "github")
        await connector.reload()

        let changing = try await changeHeldUp(connector)
        let next = Task { await connector.changeSetting("limit", to: "30") }
        try await reach { connector.choosing["limit"] == "30" }
        first.open()
        await changing.value
        await next.value

        #expect(limit(connector) == held(30))
        #expect(connector.settingProblems.isEmpty)
    }

    @Test func aChangeWithNoAnswerHoldsUpALaterOneOnlyForAWhile() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        defer { first.open() }
        let connector = ConnectorModel(
            context: try context(scripted), plugin: "github", turnLimit: .milliseconds(50))
        await connector.reload()

        _ = try await changeHeldUp(connector)
        await connector.changeSetting("limit", to: "30")

        #expect(limit(connector) == held(30))
    }

    @Test func aQuitSavesWhatWasTypedThoughAnEarlierChangeHasNoAnswer() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        defer { first.open() }
        let unsaved = UnsavedText()
        let connector = ConnectorModel(
            context: try context(scripted, unsaved: unsaved), plugin: "github", turnLimit: .milliseconds(50))
        connector.registerDrafts()
        await connector.reload()

        _ = try await changeHeldUp(connector)
        connector.draft.values["notes"] = "typed"
        let report = await unsaved.flushAll(reportShown: true)

        #expect(report.canProceed)
        #expect(marfa.made.withLock { $0 } == ["{\"notes\":\"typed\"}"])
        #expect(!connector.hasUnsavedDraft)
    }

    @Test func aQuitDoesNotWaitForAChangeAlreadySent() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        defer { first.open() }
        let unsaved = UnsavedText()
        let connector = ConnectorModel(context: try context(scripted, unsaved: unsaved), plugin: "github")
        connector.registerDrafts()
        await connector.reload()

        _ = try await changeHeldUp(connector)

        #expect(await unsaved.flushAll(reportShown: true).canProceed)
        #expect(marfa.made.withLock { $0 }.isEmpty)
    }

    /// Such a change is not sent yet, so quitting without it would lose it.
    @Test(arguments: [false, true])
    func aQuitWaitsForAChangeWaitingItsTurn(isRefused: Bool) async throws {
        let scripted = try await start(refusing: isRefused ? 30 : nil)
        defer { scripted.stop() }
        defer { first.open() }
        let unsaved = UnsavedText()
        let connectors = ConnectorsModel(context: try context(scripted, unsaved: unsaved))
        let connector = connectors.model(forPlugin: "github")
        await connector.reload()

        let changing = try await changeHeldUp(connector)
        let next = Task { await connector.changeSetting("limit", to: "30") }
        try await reach { connector.choosing["limit"] == "30" }
        // The owner leaves the page, then quits.
        connectors.closeModel(forPlugin: "github")
        let quit = Task { await unsaved.flushAll(reportShown: true) }
        first.open()
        let report = await quit.value

        #expect(report.failures.map(\.reason) == (isRefused ? ["limit is too low"] : []))
        #expect(limit(connector) == held(isRefused ? 20 : 30))
        #expect(scripted.writes.count == 2)
        await changing.value
        await next.value
        #expect(!connector.hasUnsavedDraft)
    }
}
