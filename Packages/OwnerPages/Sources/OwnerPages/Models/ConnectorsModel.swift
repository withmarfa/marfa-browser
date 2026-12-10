import Foundation
import Marfa
import MarfaAPI
import Observation

/// What the owner typed for a connector's settings.
///
/// A secret is written to the Marfa and never read back, and it leaves the draft as soon as it is sent, whatever the Marfa
/// answers.
struct ConnectorSettingsDraft: Hashable, Sendable {
    /// Plain settings, by name.
    var values: [String: String] = [:]
    /// Secret settings the owner typed, by name.
    ///
    /// These are never filled from the Marfa.
    var secrets: [String: String] = [:]
    /// Secret settings the owner chose to remove.
    var removed: Set<String> = []

    init() {}
    var isEmpty: Bool { values.isEmpty && secrets.isEmpty && removed.isEmpty }
}

/// One connector's page: how it runs, its settings and secrets, sign-in to the vendor, and the mapping into types.
///
/// ``ConnectorsModel/model(forPlugin:)`` makes one per connector and registers its drafts with the app's list of text
/// fields to save, so the settings and mapping the owner typed are saved before the app quits.
@MainActor @Observable
final class ConnectorModel: OwnerDraftHolding {
    let plugin: String
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var connector: Connector?
    private(set) var control: ConnectorControl?
    private(set) var settings: ConnectorSettings?
    private(set) var signIn: ConnectorSignInStatus?
    private(set) var mapping: ConnectorMapping?
    private(set) var previews: [ConnectorPreview] = []
    private(set) var problem: OwnerFailure?
    /// What the owner typed, kept after a refused save, except the secrets, which leave once sent.
    var draft = ConnectorSettingsDraft()
    /// The secret settings a refused save sent, which the owner types again: the model keeps no copy.
    private(set) var secretsToEnterAgain: Set<String> = []
    /// The settings the connector still needs, by name, after a save.
    private(set) var missing: [String] = []
    /// The mapping as the Marfa held it when a save of the owner's was refused because it changed meanwhile.
    private(set) var mappingConflict: ConnectorMapping?
    var mappingDraft: ConnectorMapping?
    /// The mapping as it was when the draft started.
    private var mappingBase: ConnectorMapping?

    private let context: OwnerContext
    private var slot = DraftSlot()

    init(context: OwnerContext, plugin: String) {
        self.context = context
        self.plugin = plugin
    }

    var allowance: OwnerAllowance { context.allowance(of: .connectorsManage) }
    var canManage: Bool { allowance.isAllowed }

    var isPaused: Bool { control?.isPaused ?? false }

    func reload() async {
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

    /// Asks the connector to run as soon as it can.
    func runNow() async {
        await control { server, name, instance throws(MarfaError) in
            try await server.runConnectorNow(ofPlugin: name, expecting: instance)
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
    func isSet(_ setting: ConnectorSetting) -> Bool {
        switch setting.state {
        case .plain(_, _, let isSet): isSet
        case .secret(let state): state == .set
        }
    }

    /// Whether the owner typed settings or changed the mapping and has not saved them.
    var hasUnsavedDraft: Bool { !draft.isEmpty || hasUnsavedMapping }

    func registerDrafts() { slot.register("Connector \(plugin)", holder: self, in: context) }

    @discardableResult func unregisterDrafts() -> Task<Void, Never>? { slot.unregister(from: context) }

    /// Saves the settings and the mapping the owner changed, before the app quits, closes a window or signs out.
    func saveDraft() async -> OwnerFailure? {
        if !draft.isEmpty, !(await saveSettings(asking: false)) { return problem }
        if hasUnsavedMapping, !(await saveMapping(asking: false)) { return problem }
        return nil
    }

    /// Sends what the owner typed.
    ///
    /// The secrets leave the draft as soon as they are sent, whatever the Marfa answers, and are never read back. A refusal
    /// keeps every plain value and names in ``secretsToEnterAgain`` the secrets to type again.
    @discardableResult
    func saveSettings() async -> Bool { await saveSettings(asking: true) }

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
    func startSignIn(returningTo returnTo: String? = nil) async -> URL? {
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

    // MARK: Mapping

    var hasUnsavedMapping: Bool { mappingDraft != nil && mappingDraft != mappingBase }

    /// Saves the mapping as the owner edited it.
    ///
    /// It is sent with the version the draft was read at, and a mapping another sign-in changed since is refused:
    /// ``mappingConflict`` holds what the Marfa holds now and the draft stays as edited.
    @discardableResult
    func saveMapping() async -> Bool { await saveMapping(asking: true) }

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
    func keepMyMapping() {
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
}

/// The connectors of the Marfa and the machines they run on.
@MainActor @Observable
final class ConnectorsModel {
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var connectors: [Connector] = []
    private(set) var hosts: [ConnectorHost] = []
    private(set) var problem: OwnerFailure?

    private let context: OwnerContext
    private var pages: [String: ConnectorModel] = [:]

    init(context: OwnerContext) {
        self.context = context
    }

    var allowance: OwnerAllowance { context.allowance(of: .connectorsManage) }
    var canManage: Bool { allowance.isAllowed }

    /// The page of one connector, made once and registered with the app's list of text fields to save, so what the owner
    /// typed on it is saved before the app quits.
    func model(forPlugin name: String) -> ConnectorModel {
        if let page = pages[name] { return page }
        let page = ConnectorModel(context: context, plugin: name)
        page.registerDrafts()
        pages[name] = page
        return page
    }

    /// Lets a connector's page go once the owner has left it with nothing unsaved.
    func closeModel(forPlugin name: String) {
        guard let page = pages[name], !page.hasUnsavedDraft else { return }
        page.unregisterDrafts()
        pages[name] = nil
    }

    /// Every connector page still open, for saving before the app quits.
    var openPages: [ConnectorModel] { Array(pages.values) }

    private func readHosts() async -> Result<[ConnectorHost], OwnerFailure> {
        await context.call { server throws(MarfaError) in try await server.connectorHosts() }
    }

    func reload() async {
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
}
