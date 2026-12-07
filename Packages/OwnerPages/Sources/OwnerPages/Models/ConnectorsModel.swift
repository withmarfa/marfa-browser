import Foundation
import Marfa
import MarfaAPI
import Observation

/// What the owner typed for a connector's settings.
///
/// A secret is written to the Marfa and never read back, and it leaves the draft as soon as it is sent, whatever the Marfa
/// answers.
public struct ConnectorSettingsDraft: Hashable, Sendable {
    /// Plain settings, by name.
    public var values: [String: String] = [:]
    /// Secret settings the owner typed, by name.
    ///
    /// These are never filled from the Marfa.
    public var secrets: [String: String] = [:]
    /// Secret settings the owner chose to remove.
    public var removed: Set<String> = []

    public init() {}
    public var isEmpty: Bool { values.isEmpty && secrets.isEmpty && removed.isEmpty }
}

/// One connector's page: how it runs, its settings and secrets, sign-in to the vendor, and the mapping into types.
///
/// ``ConnectorsModel/model(forPlugin:)`` makes one per connector and registers its drafts with the app's list of text
/// fields to save, so the settings and mapping the owner typed are saved before the app quits.
@MainActor @Observable
public final class ConnectorModel: OwnerDraftHolding {
    public let plugin: String
    public private(set) var load: OwnerLoad = .notLoaded
    public private(set) var connector: Connector?
    public private(set) var control: ConnectorControl?
    public private(set) var settings: ConnectorSettings?
    public private(set) var signIn: ConnectorSignInStatus?
    public private(set) var mapping: ConnectorMapping?
    public private(set) var previews: [ConnectorPreview] = []
    public private(set) var problem: OwnerFailure?
    /// What the owner typed, kept after a refused save, except the secrets, which leave once sent.
    public var draft = ConnectorSettingsDraft()
    /// The secret settings a refused save sent, which the owner types again: the model keeps no copy.
    public private(set) var secretsToEnterAgain: Set<String> = []
    /// The settings the connector still needs, by name, after a save.
    public private(set) var missing: [String] = []
    /// The mapping as the Marfa held it when a save of the owner's was refused because it changed meanwhile.
    public private(set) var mappingConflict: ConnectorMapping?
    public var mappingDraft: ConnectorMapping?
    /// The mapping as it was when the draft started.
    private var mappingBase: ConnectorMapping?

    private let context: OwnerContext
    private var slot = DraftSlot()

    public init(context: OwnerContext, plugin: String) {
        self.context = context
        self.plugin = plugin
    }

    public var allowance: OwnerAllowance { context.allowance(of: .connectorsManage) }
    public var canManage: Bool { allowance.isAllowed }

    public var isPaused: Bool { control?.isPaused ?? false }

    public func reload() async {
        guard canManage else { return }
        if control == nil { load = .loading }
        let name = plugin
        switch await context.call({ server throws(MarfaError) in try await server.connectorControl(ofPlugin: name) }) {
        case .success(let read):
            control = read
            load = .loaded
        case .failure(let failure):
            load = .failed(failure)
            return
        }
        if case .success(let read) = await context.call({ server throws(MarfaError) in
            try await server.connectorSettings(ofPlugin: name)
        }) {
            settings = read
            missing = read.missing
        }
        if case .success(let read) = await context.call({ server throws(MarfaError) in
            try await server.connectorSignIn(ofPlugin: name)
        }) {
            signIn = read
        }
        if case .success(let read) = await context.call({ server throws(MarfaError) in
            try await server.connectorMapping(ofPlugin: name)
        }) {
            mapping = read
            if !hasUnsavedMapping {
                mappingDraft = read
                mappingBase = read
            }
        }
        if case .success(let read) = await context.call({ server throws(MarfaError) in
            try await server.connectors()
        }) {
            connector = read.first { $0.source == control?.source }
        }
    }

    // MARK: Running

    public func pause() async {
        await control { server, name, instance throws(MarfaError) in
            try await server.pauseConnector(ofPlugin: name, expecting: instance)
        }
    }

    public func resume() async {
        await control { server, name, instance throws(MarfaError) in
            try await server.resumeConnector(ofPlugin: name, expecting: instance)
        }
    }

    /// Asks the connector to run as soon as it can.
    public func runNow() async {
        await control { server, name, instance throws(MarfaError) in
            try await server.runConnectorNow(ofPlugin: name, expecting: instance)
        }
    }

    /// Sets how often the connector runs, in minutes, or with `nil` goes back to its own.
    public func setInterval(minutes: Int?) async {
        await control { server, name, instance throws(MarfaError) in
            if let minutes {
                return try await server.setConnectorInterval(minutes, ofPlugin: name, expecting: instance)
            }
            return try await server.clearConnectorInterval(ofPlugin: name, expecting: instance)
        }
    }

    private func control(
        _ work: (Server, String, String?) async throws(MarfaError) -> ConnectorControl
    ) async {
        guard canManage else { return }
        problem = nil
        let name = plugin
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in try await work(server, name, instance) }) {
        case .success(let read): control = read
        case .failure(let failure):
            problem = failure
            await context.askForMore(failure)
        }
    }

    // MARK: Settings and secrets

    /// Whether `setting` holds a value.
    ///
    /// A secret is only ever told as set or not set.
    public func isSet(_ setting: ConnectorSetting) -> Bool {
        switch setting.state {
        case .plain(_, _, let isSet): isSet
        case .secret(let state): state == .set
        }
    }

    /// Whether the owner typed settings or changed the mapping and has not saved them.
    public var hasUnsavedDraft: Bool { !draft.isEmpty || hasUnsavedMapping }

    public func registerDrafts() { slot.register("Connector \(plugin)", holder: self, in: context) }

    @discardableResult public func unregisterDrafts() -> Task<Void, Never>? { slot.unregister(from: context) }

    /// Saves the settings and the mapping the owner changed, before the app quits, closes a window or signs out.
    public func saveDraft() async -> OwnerFailure? {
        if !draft.isEmpty, !(await saveSettings(asking: false)) { return problem }
        if hasUnsavedMapping, !(await saveMapping(asking: false)) { return problem }
        return nil
    }

    /// Sends what the owner typed.
    ///
    /// The secrets leave the draft as soon as they are sent, whatever the Marfa answers, and are never read back. A refusal
    /// keeps every plain value and names in ``secretsToEnterAgain`` the secrets to type again.
    @discardableResult
    public func saveSettings() async -> Bool { await saveSettings(asking: true) }

    private func saveSettings(asking: Bool) async -> Bool {
        guard canManage else {
            problem = .notPermitted(InstancePermission.connectorsManage.rawValue)
            return false
        }
        guard !draft.isEmpty else { return true }
        problem = nil
        var changes: [String: ConnectorSettingChange] = [:]
        let known = Dictionary(uniqueKeysWithValues: (settings?.settings ?? []).map { ($0.name, $0) })
        for (name, text) in draft.values {
            switch known[name]?.kind {
            case .number?:
                if let whole = Int(text) {
                    changes[name] = .number(whole)
                } else if let number = Double(text) {
                    changes[name] = .number(number)
                } else {
                    changes[name] = .text(text)
                }
            case .boolean?: changes[name] = .boolean(text == "true")
            default: changes[name] = .text(text)
            }
        }
        for (name, secret) in draft.secrets where !secret.isEmpty { changes[name] = .secret(secret) }
        for name in draft.removed { changes[name] = .remove }
        let sentSecrets = Set(draft.secrets.filter { !$0.value.isEmpty }.keys)
        let sentValues = draft.values
        let sentRemoved = draft.removed
        draft.secrets = [:]
        let sent = changes
        let name = plugin
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.changeConnectorSettings(sent, ofPlugin: name, expecting: instance)
        }) {
        case .success(let read):
            settings = read
            missing = read.missing
            // What the owner typed while the save was under way stays.
            for (name, text) in sentValues where draft.values[name] == text { draft.values[name] = nil }
            draft.removed.subtract(sentRemoved)
            secretsToEnterAgain = []
            return true
        case .failure(let failure):
            problem = failure
            secretsToEnterAgain.formUnion(sentSecrets)
            if asking { await context.askForMore(failure) }
            return false
        }
    }

    // MARK: Signing in to the vendor

    /// Starts the vendor's sign-in and gives the address the owner opens.
    ///
    /// The window that shows it belongs to the screen. The address carries the sign-in's state, so it is handed over and
    /// not kept here.
    @discardableResult
    public func startSignIn(returningTo returnTo: String? = nil) async -> URL? {
        guard canManage else { return nil }
        problem = nil
        let name = plugin
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.startConnectorSignIn(ofPlugin: name, returningTo: returnTo, expecting: instance)
        }) {
        case .success(let start):
            return start.url
        case .failure(let failure):
            problem = failure
            await context.askForMore(failure)
            return nil
        }
    }

    /// Reads how the vendor's sign-in stands, after the owner came back from it.
    public func refreshSignIn() async {
        let name = plugin
        if case .success(let read) = await context.call({ server throws(MarfaError) in
            try await server.connectorSignIn(ofPlugin: name)
        }) {
            signIn = read
        }
    }

    // MARK: Mapping

    public var hasUnsavedMapping: Bool { mappingDraft != nil && mappingDraft != mappingBase }

    /// Saves the mapping as the owner edited it.
    ///
    /// It is sent with the version the draft was read at, and a mapping another sign-in changed since is refused:
    /// ``mappingConflict`` holds what the Marfa holds now and the draft stays as edited.
    @discardableResult
    public func saveMapping() async -> Bool { await saveMapping(asking: true) }

    private func saveMapping(asking: Bool) async -> Bool {
        guard canManage, let sent = mappingDraft else { return false }
        problem = nil
        let name = plugin
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.saveConnectorMapping(sent, ofPlugin: name, expecting: instance)
        }) {
        case .success(let saved):
            mapping = saved
            mappingDraft = saved
            mappingBase = saved
            mappingConflict = nil
            return true
        case .failure(let failure):
            problem = failure
            if failure.isConflict,
                case .success(let current) = await context.call({ server throws(MarfaError) in
                    try await server.connectorMapping(ofPlugin: name)
                })
            {
                mappingConflict = current
            }
            if asking { await context.askForMore(failure) }
            return false
        }
    }

    /// Keeps the owner's changes over what the Marfa holds now, after a conflict, so the next save sends the current
    /// version and goes through.
    ///
    /// Each kind the owner did not change takes what the Marfa holds now, so a change made elsewhere to it stays.
    public func keepMyMapping() {
        guard let mappingConflict, var draft = mappingDraft else { return }
        let base = mappingBase?.kinds ?? [:]
        for name in Set(draft.kinds.keys).union(base.keys).union(mappingConflict.kinds.keys)
        where draft.kinds[name] == base[name] {
            draft.kinds[name] = mappingConflict.kinds[name]
        }
        draft.version = mappingConflict.version
        mapping = mappingConflict
        mappingBase = mappingConflict
        mappingDraft = draft
        self.mappingConflict = nil
        problem = nil
    }

    /// Takes the Marfa's mapping in place of the owner's draft.
    public func useCurrentMapping() {
        guard let mappingConflict else { return }
        mapping = mappingConflict
        mappingDraft = mappingConflict
        mappingBase = mappingConflict
        self.mappingConflict = nil
        problem = nil
    }

    /// Asks the connector what one kind would make of an item with `mapping`, changing nothing.
    @discardableResult
    public func preview(kind: String, itemID: String? = nil, with mapping: ConnectorMappingKind? = nil) async
        -> ConnectorPreview?
    {
        guard canManage else { return nil }
        problem = nil
        let name = plugin
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.createMappingPreview(
                ofPlugin: name, kind: kind, itemID: itemID, mapping: mapping, expecting: instance)
        }) {
        case .success(let made):
            previews.insert(made, at: 0)
            return made
        case .failure(let failure):
            problem = failure
            return nil
        }
    }

    /// Reads a preview again until it is ready or failed.
    public func refreshPreview(_ id: String) async {
        let name = plugin
        if case .success(let read) = await context.call({ server throws(MarfaError) in
            try await server.mappingPreview(id: id, ofPlugin: name)
        }), let index = previews.firstIndex(where: { $0.id == id }) {
            previews[index] = read
        }
    }

    /// Counts the items a mapping would rewrite, changing nothing.
    public func countRewrites(kinds: [String]? = nil) async -> ConnectorRewrite? {
        guard canManage else { return nil }
        let name = plugin
        let instance = context.instanceID
        if case .success(let read) = await context.call({ server throws(MarfaError) in
            try await server.rewriteConnectorItems(ofPlugin: name, kinds: kinds, dryRun: true, expecting: instance)
        }) {
            return read
        }
        return nil
    }
}

/// The connectors of the Marfa and the machines they run on.
@MainActor @Observable
public final class ConnectorsModel {
    public private(set) var load: OwnerLoad = .notLoaded
    public private(set) var connectors: [Connector] = []
    public private(set) var hosts: [ConnectorHost] = []
    public private(set) var problem: OwnerFailure?

    private let context: OwnerContext
    private var pages: [String: ConnectorModel] = [:]

    public init(context: OwnerContext) {
        self.context = context
    }

    public var allowance: OwnerAllowance { context.allowance(of: .connectorsManage) }
    public var canManage: Bool { allowance.isAllowed }

    /// The page of one connector, made once and registered with the app's list of text fields to save, so what the owner
    /// typed on it is saved before the app quits.
    public func model(forPlugin name: String) -> ConnectorModel {
        if let page = pages[name] { return page }
        let page = ConnectorModel(context: context, plugin: name)
        page.registerDrafts()
        pages[name] = page
        return page
    }

    /// Lets a connector's page go once the owner has left it with nothing unsaved.
    public func closeModel(forPlugin name: String) {
        guard let page = pages[name], !page.hasUnsavedDraft else { return }
        page.unregisterDrafts()
        pages[name] = nil
    }

    /// Every connector page still open, for saving before the app quits.
    var openPages: [ConnectorModel] { Array(pages.values) }

    private func readHosts() async -> Result<[ConnectorHost], OwnerFailure> {
        await context.call { server throws(MarfaError) in try await server.connectorHosts() }
    }

    public func reload() async {
        guard canManage else { return }
        if connectors.isEmpty { load = .loading }
        switch await context.call({ server throws(MarfaError) in try await server.connectors() }) {
        case .success(let read):
            connectors = read.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            load = .loaded
        case .failure(let failure):
            load = .failed(failure)
            return
        }
        let hostsRead = await readHosts()
        if case .success(let read) = hostsRead {
            hosts = read
        }
    }

    /// Makes a host and answers the one-time link its machine is set up with, for the caller to show once.
    ///
    /// The link is not kept here.
    @discardableResult
    public func addHost(named name: String) async -> ConnectorHostLink? {
        guard canManage else { return nil }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.createConnectorHost(named: name, expecting: instance)
        }) {
        case .success(let link):
            await reload()
            return link
        case .failure(let failure):
            problem = failure
            await context.askForMore(failure)
            return nil
        }
    }

    /// Moves a connector to a host, or with `nil` back to the Marfa.
    @discardableResult
    public func assign(plugin: String, toHost host: String?) async -> Bool {
        guard canManage else { return false }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.assignConnector(ofPlugin: plugin, toHost: host, expecting: instance)
        }) {
        case .success:
            await reload()
            return true
        case .failure(let failure):
            problem = failure
            return false
        }
    }

    @discardableResult
    public func removeHost(_ host: ConnectorHost) async -> Bool {
        guard canManage else { return false }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.deleteConnectorHost(id: host.id, expecting: instance)
        }) {
        case .success:
            await reload()
            return true
        case .failure(let failure):
            if failure.isGone { await reload() } else { problem = failure }
            return false
        }
    }
}
