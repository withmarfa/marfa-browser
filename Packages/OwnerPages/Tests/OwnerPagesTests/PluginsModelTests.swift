import BrowserDesign
import Foundation
import Marfa
import MarfaAPI
import Synchronization
import Testing

@testable import OwnerPages

private typealias F = PluginFixtures

private let tickets = F.Published(
    name: "tickets", title: "Tickets", version: "1.2.0", marfa: "0.0.100", hasConnector: false)
private let raindrop = F.Published(
    name: "raindrop", title: "Raindrop.io", version: "0.4.0", marfa: "0.0.100", hasConnector: true)
private let calendar = F.Published(
    name: "calendar", title: "Calendar", version: "2.0.0", marfa: "0.0.200", hasConnector: true)

/// A scripted Marfa that holds a list of installed plugins, serves a published release, and installs and removes as the
/// Marfa does.
private final class PluginMarfa: Sendable {
    let installed: Mutex<[String]>
    let release: [F.Published]
    let refuseInstall: (status: Int, code: String, details: String?)?

    init(
        installed: [String] = [], release: [F.Published] = [tickets, raindrop, calendar],
        refuseInstall: (status: Int, code: String, details: String?)? = nil
    ) {
        self.installed = Mutex(installed)
        self.release = release
        self.refuseInstall = refuseInstall
    }

    func answer(_ request: ScriptedMarfa.Request) -> ScriptedMarfa.Reply {
        switch (request.method, request.path) {
        case ("GET", "/overview"): return .ok(F.overview(release: "0.0.141"))
        case ("GET", "/plugins"): return .ok(F.list(installed.withLock { $0 }))
        case ("POST", "/plugins"):
            if let refuseInstall {
                return .refusal(refuseInstall.status, refuseInstall.code, details: refuseInstall.details)
            }
            guard let sent = request.json, let name = sent["name"] as? String, let title = sent["title"] as? String,
                let version = sent["version"] as? String
            else { return .refusal(400, "validation_error") }
            let had = installed.withLock { list in
                let had = list.contains { $0.contains("\"name\":\"\(name)\"") }
                list.removeAll { $0.contains("\"name\":\"\(name)\"") }
                list.append(F.plugin(name, title: title, version: version, types: ["common.\(name)"]))
                return had
            }
            return .ok(F.installed(name, title: title, version: version, outcome: had ? "updated" : "installed"))
        case ("DELETE", let path) where path.hasPrefix("/plugins/"):
            let name = String(path.dropFirst("/plugins/".count))
            installed.withLock { list in list.removeAll { $0.contains("\"name\":\"\(name)\"") } }
            return .ok(
                "{\"removed\":{\"name\":\"\(name)\",\"version\":\"1.0.0\",\"connector\":{\"source\":\"\(name)\","
                    + "\"key_id\":null,\"registrations\":[\"r1\",\"r2\"]}},"
                    + "\"kept\":{\"types\":[\"common.bookmark\",\"common.highlight\"],\"edge_types\":[],"
                    + "\"connector\":{\"source\":\"\(name)\",\"state\":true,\"agreements\":3}}}")
        default: return F.released(release, at: request.path) ?? .refusal(404, "not_found")
        }
    }
}

/// Counts the installs a scripted Marfa was sent and the times the owner was asked to confirm it is them.
private final class Tally: Sendable {
    private let sent = Mutex(0)
    private let askedTimes = Mutex(0)

    var installs: Int { sent.withLock { $0 } }
    var asked: Int { askedTimes.withLock { $0 } }

    /// Counts one more install, and answers how many there have been.
    func install() -> Int { Self.next(sent) }

    /// Counts one more time the owner was asked, and answers how many there have been.
    func ask() -> Int { Self.next(askedTimes) }

    private static func next(_ count: borrowing Mutex<Int>) -> Int {
        count.withLock { count in
            count += 1
            return count
        }
    }
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct PluginsModelTests {
    private func model(
        _ scripted: ScriptedMarfa, confirm: (@MainActor (UInt64) async throws(MarfaError) -> Void)? = nil
    ) throws -> PluginsModel {
        PluginsModel(
            context: OwnerContext(
                server: try scripted.server(), grants: FixedGrants.everything, instanceID: F.instance,
                confirm: confirm),
            catalog: try F.catalog(of: scripted))
    }

    /// A scripted Marfa that answers as `marfa` does, except that an install is asked for a recent sign-in while
    /// `challenged` says so for that install's number, counted from 1.
    private func start(
        _ marfa: PluginMarfa, _ tally: Tally, challenged: @escaping @Sendable (Int) -> Bool
    ) async throws -> ScriptedMarfa {
        try await ScriptedMarfa.start { request in
            guard request.method == "POST", request.path == "/plugins" else { return marfa.answer(request) }
            return challenged(tally.install()) ? .recentSignInNeeded : marfa.answer(request)
        }
    }

    @Test func installSendsTheBundleAsPublishedAndTheRowSaysInstalledInItsPlace() async throws {
        let marfa = PluginMarfa()
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let tally = Tally()
        let plugins = try model(scripted) { _ throws(MarfaError) in _ = tally.ask() }
        await plugins.reload()
        let order = plugins.available.map(\.id)
        let entry = try #require(plugins.index.first { $0.name == "tickets" })

        await plugins.install(entry, confirmingWith: nil)

        #expect(tally.asked == 0, "The Marfa did not ask, so the owner is not asked to confirm")
        let sent = try #require(scripted.requests(to: "/plugins").first { $0.method == "POST" })
        #expect(sent.text == tickets.bundle)
        #expect(sent.headers["x-marfa-instance-id"] == F.instance)
        #expect(plugins.progress["tickets"] == .installed)
        #expect(plugins.installed.map(\.name) == ["tickets"])
        #expect(plugins.available.map(\.id) == order)
        #expect(plugins.available.first { $0.id == "tickets" }?.standing == .installed)
    }

    @Test func anUpdateIsAnInstallOfTheLaterVersion() async throws {
        let marfa = PluginMarfa(installed: [F.plugin("tickets", title: "Tickets", version: "1.0.0")])
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let plugins = try model(scripted)
        await plugins.reload()
        let installed = try #require(plugins.installed.first)
        #expect(plugins.update(for: installed)?.version.description == "1.2.0")
        #expect(
            PluginStatus.of(installed, registration: nil, control: nil, needsOwner: false, hasUpdate: true)
                == .updateAvailable)

        await plugins.update(installed, confirmingWith: nil)

        let sent = try #require(scripted.writes.first)
        #expect(sent.method == "POST" && sent.path == "/plugins")
        #expect(sent.json?["version"] as? String == "1.2.0")
        #expect(plugins.installed.first?.version.description == "1.2.0")
        #expect(plugins.update(for: try #require(plugins.installed.first)) == nil)
    }

    @Test func aRefusedInstallKeepsItsRowAndSaysWhy() async throws {
        let marfa = PluginMarfa(refuseInstall: (409, "type_exists", nil))
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let plugins = try model(scripted)
        await plugins.reload()
        let order = plugins.available.map(\.id)
        let entry = try #require(plugins.index.first { $0.name == "tickets" })

        await plugins.install(entry, confirmingWith: nil)

        #expect(plugins.progress["tickets"] == .failed(Words.installTypeExists.string))
        #expect(plugins.available.map(\.id) == order)
        #expect(plugins.available.first { $0.id == "tickets" }?.standing == .available)
        #expect(plugins.installed.isEmpty)

        plugins.clearRefusals(ofPlugin: "tickets")
        #expect(plugins.progress["tickets"] == nil)
    }

    // MARK: Confirming it's you

    @Test func anInstallTheMarfaChallengesHasTheOwnerConfirmOnceAndSendsTheSameBundleAgain() async throws {
        let tally = Tally()
        let scripted = try await start(PluginMarfa(), tally) { $0 == 1 }
        defer { scripted.stop() }
        let ages = Mutex<[UInt64]>([])
        let plugins = try model(scripted) { age throws(MarfaError) in ages.withLock { $0.append(age) } }
        await plugins.reload()

        await plugins.install(try #require(plugins.index.first { $0.name == "tickets" }), confirmingWith: nil)

        #expect(ages.withLock { $0 } == [OwnerContext.recentSignInGrace])
        let sent = scripted.requests(to: "/plugins").filter { $0.method == "POST" }
        #expect(sent.map(\.body) == [Data(tickets.bundle.utf8), Data(tickets.bundle.utf8)])
        #expect(plugins.progress["tickets"] == .installed)
        #expect(plugins.installed.map(\.name) == ["tickets"])
    }

    @Test func anOwnerWhoClosesOrDeclinesTheSheetInstallsNothingAndTryAgainAsksAgain() async throws {
        let tally = Tally()
        // The Marfa asks until the owner confirms, which they do the third time they are asked.
        let scripted = try await start(PluginMarfa(), tally) { _ in tally.asked < 3 }
        defer { scripted.stop() }
        let plugins = try model(scripted) { _ throws(MarfaError) in
            switch tally.ask() {
            case 1: throw .canceled(message: "closed")
            case 2: throw .forbidden(code: "access_denied", message: "the owner did not approve", server: nil)
            default: break
            }
        }
        await plugins.reload()
        let entry = try #require(plugins.index.first { $0.name == "tickets" })

        await plugins.install(entry, confirmingWith: nil)
        #expect(plugins.progress["tickets"] == .failed(Words.failureNotConfirmed.string))
        #expect(tally.installs == 1)

        await plugins.install(entry, confirmingWith: nil)
        #expect(plugins.progress["tickets"] == .failed(Words.failureNotConfirmed.string))
        #expect(tally.installs == 2)

        await plugins.install(entry, confirmingWith: nil)
        #expect(tally.asked == 3)
        #expect(tally.installs == 4)
        #expect(plugins.progress["tickets"] == .installed)
    }

    @Test func aSecondChallengeAfterConfirmingFailsOnceAndTheNextTryConfirmsAgain() async throws {
        let tally = Tally()
        // Another client's sign-in is kept while the sheet shows, so the install sent again is challenged again.
        let scripted = try await start(PluginMarfa(), tally) { $0 < 4 }
        defer { scripted.stop() }
        let plugins = try model(scripted) { _ throws(MarfaError) in _ = tally.ask() }
        await plugins.reload()
        let entry = try #require(plugins.index.first { $0.name == "tickets" })

        await plugins.install(entry, confirmingWith: nil)

        #expect(tally.asked == 1)
        #expect(tally.installs == 2)
        #expect(plugins.progress["tickets"] == .failed(Words.failureConfirmationNeeded.string))
        #expect(plugins.installed.isEmpty)

        await plugins.install(entry, confirmingWith: nil)

        #expect(tally.asked == 2)
        #expect(tally.installs == 4)
        #expect(plugins.progress["tickets"] == .installed)
    }

    @Test func aKeyIsToldToUseTheAppItSignedInWithAndNoSheetShows() async throws {
        let refusing = try await ScriptedMarfa.start {
            PluginMarfa(refuseInstall: (403, "app_sign_in_required", nil)).answer($0)
        }
        defer { refusing.stop() }
        let tally = Tally()
        let plugins = try model(refusing) { _ throws(MarfaError) in _ = tally.ask() }
        await plugins.reload()

        await plugins.install(try #require(plugins.index.first { $0.name == "tickets" }), confirmingWith: nil)

        #expect(tally.asked == 0)
        #expect(refusing.writes.count == 1)
        #expect(plugins.progress["tickets"] == .failed(Words.failureAppSignInRequired.string))

        // A key the Marfa challenges has no sign-in to confirm, as the app lends it with no sheet of its own.
        let challenging = try await start(PluginMarfa(), Tally()) { _ in true }
        defer { challenging.stop() }
        let keyed = try model(challenging)
        await keyed.reload()

        await keyed.install(try #require(keyed.index.first { $0.name == "tickets" }), confirmingWith: nil)

        #expect(challenging.writes.count == 1)
        #expect(keyed.progress["tickets"] == .failed(Words.failureAppSignInRequired.string))
    }

    @Test func aResendThatCannotReachTheMarfaSaysItNeedsAConnection() async throws {
        let tally = Tally()
        let scripted = try await start(PluginMarfa(), tally) { _ in true }
        defer { scripted.stop() }
        let gone = try Server(url: try ScriptedMarfa.gone(), key: "mk_test")
        let lease = OwnerLease(server: try scripted.server(), grants: FixedGrants.everything)
        // The connection goes while the sheet shows.
        let plugins = PluginsModel(
            context: OwnerContext(
                lease: lease, instanceID: F.instance, confirm: { _ throws(MarfaError) in lease.server = gone }),
            catalog: try F.catalog(of: scripted))
        await plugins.reload()

        await plugins.install(try #require(plugins.index.first { $0.name == "tickets" }), confirmingWith: nil)

        #expect(tally.installs == 1)
        #expect(plugins.progress["tickets"] == .failed(Words.failureOffline.string))
        #expect(plugins.installed.isEmpty)
    }

    @Test func aFileTheMarfaChallengesIsSentAgainAsTheOwnerChoseIt() async throws {
        let tally = Tally()
        let scripted = try await start(PluginMarfa(), tally) { $0 == 1 }
        defer { scripted.stop() }
        let plugins = try model(scripted) { _ throws(MarfaError) in _ = tally.ask() }
        await plugins.reload()
        // Bytes a rewrite would change: a carriage return, a decomposed "é" and a trailing space.
        let chosen = Data("{\"name\":\"notes\",\"title\":\"Notes e\u{301}\",\r\n\"version\":\"1.0.0\"} ".utf8)

        #expect(await plugins.install(file: chosen, confirmingWith: nil))

        #expect(tally.asked == 1)
        let sent = scripted.requests(to: "/plugins").filter { $0.method == "POST" }
        #expect(sent.map(\.body) == [chosen, chosen])
        #expect(plugins.installedFromFile?.name == "notes")
        #expect(plugins.problem == nil)
    }

    @Test func aRemovalOfAPluginAlreadyGoneTakesItOffTheListAndSaysNothingUnderIt() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins"): .ok(F.list([F.plugin("raindrop", title: "Raindrop.io")]))
            case ("DELETE", "/plugins/raindrop"): .refusal(404, "plugin_not_found")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let plugins = try model(scripted)
        await plugins.refreshInstalled()
        let plugin = try #require(plugins.installed.first)

        #expect(await plugins.remove(plugin) == nil)

        #expect(plugins.installed.isEmpty)
        #expect(plugins.rowProblems["raindrop"] == nil)
        #expect(plugins.load == .loaded)
    }

    @Test func aBundleThatDoesNotMatchTheIndexIsNeverSent() async throws {
        let altered = F.Published(
            name: "tickets", title: "Tickets", version: "1.2.0", marfa: "0.0.100", hasConnector: false)
        let marfa = PluginMarfa(release: [altered])
        let scripted = try await ScriptedMarfa.start { request in
            request.path == "\(F.release)/tickets.plugin.json" ? .ok(altered.bundle + " ") : marfa.answer(request)
        }
        defer { scripted.stop() }
        let plugins = try model(scripted)
        await plugins.reload()

        await plugins.install(try #require(plugins.index.first), confirmingWith: nil)

        #expect(scripted.writes.isEmpty)
        #expect(plugins.progress["tickets"] == .failed(Words.installBundleAltered.string))
    }

    @Test func removeSendsTheDeleteAndSaysWhatTheMarfaKept() async throws {
        let marfa = PluginMarfa(installed: [
            F.plugin("raindrop", title: "Raindrop.io", connector: true, types: ["common.bookmark", "common.highlight"])
        ])
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let plugins = try model(scripted)
        await plugins.reload()
        let plugin = try #require(plugins.installed.first)

        let removal = try #require(await plugins.remove(plugin))

        let sent = try #require(scripted.writes.first)
        #expect(sent.method == "DELETE" && sent.path == "/plugins/raindrop")
        #expect(sent.headers["x-marfa-instance-id"] == F.instance)
        #expect(plugins.installed.isEmpty)
        #expect(plugins.removed == removal)
        let outcome = PluginRemovalWords.outcome(removal)
        #expect(outcome.contains(Words.removedKept(Words.typeCount(2))))
        #expect(outcome.contains(Words.removedRegistrations(2)))
        #expect(outcome.contains(Words.removedSourceKept(3)))
    }

    @Test func theRemoveAlertSaysWhatGoesAndWhatStays() async throws {
        let connector = try await F.decodedPlugin(
            F.plugin("raindrop", title: "Raindrop.io", connector: true, types: ["common.bookmark"], edgeTypes: ["e1"]))
        let alert = PluginRemovalWords.alert(for: connector)
        #expect(
            alert.hasPrefix(
                Words.removeKeeps([Words.pluginTypeOne.string, Words.edgeTypeOne.string].formatted(.list(type: .and)))))
        #expect(alert.contains(Words.removeConnectorGoes.string))
        #expect(alert.contains(Words.removeConnectorSettingsGo.string))
        #expect(alert.contains(Words.removeSourceKeeps.string))

        let family = try await F.decodedPlugin(F.plugin("tickets", title: "Tickets", types: ["a", "b", "c"]))
        let familyAlert = PluginRemovalWords.alert(for: family)
        #expect(familyAlert == Words.removeKeeps(Words.typeCount(3)))
        #expect(!familyAlert.contains(Words.removeConnectorGoes.string))
    }

    @Test func theChipsCountEachKind() async throws {
        let marfa = PluginMarfa(installed: [
            F.plugin("raindrop", title: "Raindrop.io", connector: true),
            F.plugin("github", title: "GitHub", connector: true),
            F.plugin("tickets", title: "Tickets"),
        ])
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let plugins = try model(scripted)
        await plugins.reload()

        let counts = PluginFilter.counts(plugins.installed.map(PluginKind.init))
        #expect(counts == [.all: 3, .connectors: 2, .typeFamilies: 1])
        #expect(plugins.installed(.typeFamilies).map(\.name) == ["tickets"])
        #expect(plugins.availableCounts(matching: "") == [.all: 3, .connectors: 2, .typeFamilies: 1])
    }

    @Test func theCatalogFiltersBySearchAndByTheMarfaRelease() async throws {
        let marfa = PluginMarfa()
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let plugins = try model(scripted)
        await plugins.reload()

        #expect(plugins.available(matching: "rain").map(\.id) == ["raindrop"])
        #expect(plugins.available(matching: "  TICK ").map(\.id) == ["tickets"])
        #expect(plugins.available(matching: "for marfa", .typeFamilies).map(\.id) == ["tickets"])
        #expect(plugins.available(matching: "nothing like it").isEmpty)
        let needs = try #require(plugins.available.first { $0.id == "calendar" })
        guard case .needsNewerServer(let wanted, let running) = needs.standing else {
            Issue.record("Calendar needs Marfa 0.0.200, and the Marfa runs 0.0.141")
            return
        }
        #expect(wanted.description == "0.0.200" && running.description == "0.0.141")
        #expect(plugins.available.first { $0.id == "tickets" }?.standing == .available)
    }

    @Test func anUnreachableIndexLeavesTheInstalledListUsable() async throws {
        let marfa = PluginMarfa(installed: [F.plugin("tickets", title: "Tickets")])
        let scripted = try await ScriptedMarfa.start { request in
            request.path.hasPrefix(F.release) ? .status(500, "") : marfa.answer(request)
        }
        defer { scripted.stop() }
        let plugins = try model(scripted)
        await plugins.reload()

        #expect(plugins.load == .loaded)
        #expect(plugins.installed.map(\.name) == ["tickets"])
        #expect(plugins.catalogProblem == .unreachable)
        #expect(plugins.available.isEmpty)
    }

    /// GitHub answers 404 for a proof a release does not have, and anything else is a proof that did not arrive.
    @Test(arguments: [
        (status: 404, problem: CatalogProblem.unproven), (status: 403, problem: CatalogProblem.proofUnavailable),
    ])
    func aReleaseWithNoProofListsNothingAndIsToldApartFromAProofThatDidNotArrive(
        status: Int, problem: CatalogProblem
    ) async throws {
        let marfa = PluginMarfa(installed: [F.plugin("tickets", title: "Tickets")])
        let scripted = try await ScriptedMarfa.start { request in
            request.path == F.releaseProof ? .status(status, "") : marfa.answer(request)
        }
        defer { scripted.stop() }
        let plugins = try model(scripted)
        await plugins.reload()

        #expect(plugins.catalogProblem == problem)
        #expect(plugins.available.isEmpty)
        #expect(plugins.installed.map(\.name) == ["tickets"])
    }

    @Test func aReleaseWhoseProofDoesNotHoldListsNothing() async throws {
        let marfa = PluginMarfa()
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let plugins = PluginsModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything),
            catalog: try PluginRelease(address: scripted.url.absoluteString + F.release))
        await plugins.reload()

        #expect(plugins.catalogProblem == .unproven)
        #expect(plugins.available.isEmpty)
    }

    @Test func anInstallSaysWhetherTheReleaseCannotBeProvedOrItsProofDidNotArrive() {
        let address = "https://plugins.test.marfa.so/v0.0.43"
        let unproven: [PluginReleaseError] = [
            .releaseUntagged(address: address), .proofMissing(address: address),
            .proofFailed(address: address, reason: "another repository made it"),
        ]
        #expect(unproven.allSatisfy { PluginsModel.reason($0) == Words.installUnproven.string })
        #expect(
            PluginsModel.reason(.proofUnavailable(address: address, reason: "no answer"))
                == Words.installProofUnavailable.string)
    }

    @Test func aProofThisAppIsTooOldToCheckSaysToUpdateTheAppAndOffersNoTryAgain() {
        let outdated = PluginReleaseError.proofOutdated(
            address: "https://plugins.test.marfa.so/v0.0.43", reason: "it names a new key")
        #expect(!CatalogProblem(outdated).canTryAgain)
        #expect(CatalogProblem(outdated).detail == .catalogProofOutdated)
        #expect(PluginsModel.reason(outdated) == Words.installProofOutdated.string)
    }

    @Test func aReadOfTheIndexCanceledAsThePageGoesKeepsTheListItHad() async throws {
        let marfa = PluginMarfa(installed: [])
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let plugins = try model(scripted)
        await plugins.reload()
        let listed = plugins.index.count

        let read = Task { await plugins.readCatalog() }
        read.cancel()
        await read.value

        #expect(plugins.catalogProblem == nil)
        #expect(plugins.index.count == listed && listed > 0)
    }

    @Test func theStatusSaysWhatNeedsTheOwnerFirst() async throws {
        let connector = try await F.decodedPlugin(
            F.plugin("raindrop", title: "Raindrop.io", connector: true, host: "h1"))
        let noHost = try await F.decodedPlugin(F.plugin("raindrop", title: "Raindrop.io", connector: true))
        let family = try await F.decodedPlugin(F.plugin("tickets", title: "Tickets", types: ["a", "b"]))

        #expect(
            PluginStatus.of(connector, registration: nil, control: nil, needsOwner: false, hasUpdate: false)
                == .notRunYet)
        #expect(
            PluginStatus.of(noHost, registration: nil, control: nil, needsOwner: true, hasUpdate: true) == .needsYou)
        let types = PluginStatus.of(family, registration: nil, control: nil, needsOwner: false, hasUpdate: false)
        #expect(types == .types(2) && types.words == Words.typeCount(2))
        #expect(PluginStatus.active.tone == .quiet && PluginStatus.waiting.tone == .working)
        #expect(PluginStatus.needsYou.tone == .needsYou && PluginStatus.failed.tone == .needsYou)
        #expect(
            PluginDetail.line(for: family, hostName: nil, onThisMac: false, update: nil)
                == Words.detailTypeFamily("1.0.0"))
        #expect(
            PluginDetail.line(for: connector, hostName: "Studio Mac", onThisMac: false, update: nil)
                == Words.detailConnector("1.0.0") + " " + Words.runsOnHost("Studio Mac"))
        #expect(
            PluginDetail.line(for: connector, hostName: "Studio Mac", onThisMac: true, update: nil)
                == Words.detailConnector("1.0.0") + " " + Words.pluginRunsOnThisMac.string)
    }
}
