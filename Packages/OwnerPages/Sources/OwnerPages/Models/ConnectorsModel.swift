import AuthenticationServices
import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import Observation
import SwiftUI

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

    init() {}
    var isEmpty: Bool { values.isEmpty && secrets.isEmpty }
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
    /// Why a switch, a pop-up or a removal was refused, or why a secret was not sent, by setting name, said under its row.
    private(set) var settingProblems: [String: String] = [:]
    /// The value a switch or pop-up shows while its change is on its way, by setting name.
    private(set) var choosing: [String: String] = [:]
    /// The mapping as the Marfa held it when a save of the owner's was refused because it changed meanwhile.
    private(set) var mappingConflict: ConnectorMapping?
    var mappingDraft: ConnectorMapping?
    /// The mapping as it was when the draft started.
    private var mappingBase: ConnectorMapping?

    private let context: OwnerContext
    /// How long a change to the settings waits for the one before it.
    ///
    /// It is well under ``UnsavedText/patience``, so a quit still saves behind a change that has no answer.
    private let turnLimit: Duration
    /// The change to the settings the owner made last, which the next one waits for.
    private var lastChange: Task<SettingsRefusal?, Never>?
    /// How many changes to the settings wait for an earlier one, and so are not sent yet.
    private var changesWaiting = 0
    private var slot = DraftSlot()

    init(context: OwnerContext, plugin: String, turnLimit: Duration = .seconds(5)) {
        self.context = context
        self.plugin = plugin
        self.turnLimit = turnLimit
    }

    var allowance: OwnerAllowance { context.allowance(of: .connectorsManage) }
    var canManage: Bool { allowance.isAllowed }

    var isPaused: Bool { control?.isPaused ?? false }

    /// The required settings the connector still needs, by name.
    var missing: [String] { settings?.missing ?? [] }

    /// What the connector still needs of the owner on the Marfa, but for the settings in `filled`, which the Apple
    /// bridge fills.
    func gaps(leavingOut filled: Set<String>) -> ConnectorGaps {
        .of(settings: settings, signIn: signIn, leavingOut: filled)
    }

    func reload() async {
        guard canManage else { return }
        if control == nil { load = .loading }
        let name = plugin
        switch await context.call({ server throws(MarfaError) in try await server.connectorControl(ofPlugin: name) }) {
        case .success(let read):
            control = read
            load = .loaded
        case .failure(let failure):
            load = load.after(failure)
            return
        }
        if case .success(let read) = await context.call({ server throws(MarfaError) in
            try await server.connectorSettings(ofPlugin: name)
        }) {
            settings = read
        }
        await reloadSignIn()
        if case .success(let read) = await context.call({ server throws(MarfaError) in
            try await server.connectorMapping(ofPlugin: name)
        }) {
            mapping = read
            if !hasUnsavedMapping {
                mappingDraft = read
                mappingBase = read
            }
        }
        await reloadRegistration()
    }

    private func reloadSignIn() async {
        let name = plugin
        if case .success(let read) = await context.call({ server throws(MarfaError) in
            try await server.connectorSignIn(ofPlugin: name)
        }) {
            signIn = read
        }
    }

    /// Reads the registration the connector's current key made, by its ID, and its runs.
    ///
    /// A read that fails keeps what the last one found.
    private func reloadRegistration() async {
        if let id = control?.registration {
            switch await context.call({ server throws(MarfaError) in try await server.connector(id: id) }) {
            case .success(let read): connector = read
            case .failure(.notFound): connector = nil
            case .failure: break
            }
        } else {
            connector = nil
        }
        if let connector {
            await reloadRuns(of: connector.id)
        } else {
            runs = []
            nextRuns = nil
        }
    }

    // MARK: Runs

    /// The connector's runs, newest first, as many as the owner has asked to see.
    private(set) var runs: [ConnectorRun] = []
    /// Where the next page of runs starts, or `nil` once the oldest is shown.
    private var nextRuns: String?

    /// How many runs the page shows first, and how many more Show More adds.
    static let firstRuns = 5
    static let moreRuns = 20
    /// How often the page reads the connector again while a run it waits for has not been reported.
    static let followEvery: Duration = .seconds(15)

    var canShowMoreRuns: Bool { nextRuns != nil }

    /// Reads the newest runs of the registration `id` again, as many as are shown now and at least the first five.
    ///
    /// A read that fails keeps the runs shown.
    func reloadRuns(of id: String) async {
        guard let read = await readRuns(of: id, after: nil, count: max(Self.firstRuns, runs.count)) else { return }
        runs = read.runs
        nextRuns = read.next
    }

    /// Adds the next twenty runs, older than those shown.
    ///
    /// An answer that comes after the runs shown were read again is left out, since it no longer follows them.
    func showMoreRuns(of id: String) async {
        guard let after = nextRuns else { return }
        guard let read = await readRuns(of: id, after: after, count: Self.moreRuns), nextRuns == after else { return }
        let shown = Set(runs.map(\.id))
        runs += read.runs.filter { !shown.contains($0.id) }
        nextRuns = read.next
    }

    /// Reads `count` runs after the cursor `after`, page by page, since the Marfa may answer a page short of its limit
    /// with more to follow.
    private func readRuns(of id: String, after: String?, count: Int) async -> (runs: [ConnectorRun], next: String?)? {
        var read: [ConnectorRun] = []
        var cursor = after
        repeat {
            let limit = min(count - read.count, 200)
            let from = cursor
            switch await context.call({ server throws(MarfaError) in
                try await server.connectorRuns(id: id, after: from, limit: limit)
            }) {
            case .success(let page):
                read += page.runs
                cursor = page.next
            case .failure: return nil
            }
        } while read.count < count && cursor != nil
        return (read, cursor)
    }

    /// Reads the connector's controls, registration and runs every ``followEvery`` until the task ends, so a run the
    /// page waits for shows once it is reported.
    func follow() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: Self.followEvery)
            guard !Task.isCancelled, canManage else { return }
            await reloadControl()
            await reloadRegistration()
        }
    }

    // MARK: Running

    /// Asks the connector to run as soon as it can.
    func runNow() async {
        await control { server, name, instance throws(MarfaError) in
            try await server.runConnectorNow(ofPlugin: name, expecting: instance)
        }
    }

    /// Stops the connector from running until it is resumed.
    ///
    /// What it brought in stays.
    func pause() async {
        await control { server, name, instance throws(MarfaError) in
            try await server.pauseConnector(ofPlugin: name, expecting: instance)
        }
    }

    /// Lets a paused connector run again.
    func resume() async {
        await control { server, name, instance throws(MarfaError) in
            try await server.resumeConnector(ofPlugin: name, expecting: instance)
        }
    }

    /// The choices of how often the connector runs, in minutes, within the 5 to 1,440 the Marfa takes.
    static let intervals = [5, 15, 30, 60, 360, 1440]

    /// Sets how often the connector runs, or with `nil` goes back to the connector's own default.
    func setInterval(minutes: Int?) async {
        if let minutes {
            await control { server, name, instance throws(MarfaError) in
                try await server.setConnectorInterval(minutes, ofPlugin: name, expecting: instance)
            }
        } else {
            await control { server, name, instance throws(MarfaError) in
                try await server.clearConnectorInterval(ofPlugin: name, expecting: instance)
            }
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

    /// Whether the owner typed settings or changed the mapping and has not saved them, or a change to a setting is not
    /// sent yet.
    var hasUnsavedDraft: Bool { !draft.isEmpty || hasUnsavedMapping || changesWaiting > 0 }

    func registerDrafts() { slot.register("Connector \(plugin)", holder: self, in: context) }

    @discardableResult func unregisterDrafts() -> Task<Void, Never>? { slot.unregister(from: context) }

    /// Saves the settings and the mapping the owner changed, before the app quits, closes a window or signs out.
    ///
    /// It also waits for a change to a setting that is not sent yet. One already sent goes on by itself.
    func saveDraft() async -> OwnerFailure? {
        let waiting = changesWaiting > 0 ? lastChange : nil
        if !draft.isEmpty, !(await saveSettings(asking: false)) { return problem }
        if hasUnsavedMapping, !(await saveMapping(asking: false)) { return problem }
        return await waiting?.value?.failure
    }

    /// Keeps what the owner typed in the field of the plain setting `name`, which shows `held` until they type.
    ///
    /// A field can hand back the text it already shows as it loses the keyboard. That is no change: sent, it would make a
    /// default a value of the setting's own.
    func typeDraft(_ text: String, for name: String, holding held: String) {
        guard !text.utf8.elementsEqual((draft.values[name] ?? held).utf8) else { return }
        draft.values[name] = text
    }

    /// Whether the control of `setting` shows its default: the Marfa holds no value for it, and the owner gave none.
    func showsDefault(_ setting: ConnectorSetting) -> Bool {
        guard case .plain(_, .some, isSet: false) = setting.state else { return false }
        return draft.values[setting.name] == nil && choosing[setting.name] == nil
    }

    /// Sends what the owner typed.
    ///
    /// The secrets leave the draft as soon as they are sent, whatever the Marfa answers, and are never read back. A refusal
    /// keeps every plain value and names in ``secretsToEnterAgain`` the secrets to type again.
    @discardableResult
    func saveSettings() async -> Bool { await saveSettings(asking: true) }

    /// A secret as it is sent: without the whitespace a paste brings, since a secret cannot start or end with it. `nil`
    /// when nothing is left.
    static func trimmedSecret(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Saves the secret setting `name` the owner typed, with the rest of the draft.
    ///
    /// A secret of only whitespace sends nothing, stays in its field, and ``settingProblems`` says nothing was entered.
    @discardableResult
    func saveSecret(_ name: String) async -> Bool {
        settingProblems[name] = nil
        guard Self.trimmedSecret(draft.secrets[name] ?? "") != nil else {
            settingProblems[name] = Words.secretNothingEntered.string
            return false
        }
        return await saveSettings()
    }

    /// Sends one plain setting's typed text, as its field loses the keyboard, and nothing else.
    ///
    /// An emptied field goes back to its default. The secrets and the other values the owner typed stay in the draft,
    /// unsent. A refusal keeps the text.
    @discardableResult
    func saveSetting(_ name: String) async -> Bool {
        guard canManage else {
            problem = .notPermitted(InstancePermission.connectorsManage.rawValue)
            return false
        }
        guard let text = draft.values[name] else { return true }
        problem = nil
        let kind = settings?.settings.first { $0.name == name }?.kind
        guard await send([name: Self.change(text, kind: kind)], secrets: [], asking: true) else { return false }
        if draft.values[name]?.utf8.elementsEqual(text.utf8) == true { draft.values[name] = nil }
        return true
    }

    /// Sends the secret `name` that the owner pasted, and nothing else.
    ///
    /// The text never enters the draft, so the model holds it only while it is on its way, whatever the Marfa answers. A
    /// refusal names the secret in ``secretsToEnterAgain``; a text of only whitespace sends nothing and
    /// ``settingProblems`` says nothing was entered.
    @discardableResult
    func sendSecret(_ name: String, text: String) async -> Bool {
        guard canManage else {
            problem = .notPermitted(InstancePermission.connectorsManage.rawValue)
            return false
        }
        settingProblems[name] = nil
        guard let secret = Self.trimmedSecret(text) else {
            settingProblems[name] = Words.secretNothingEntered.string
            return false
        }
        problem = nil
        guard await send([name: .secret(secret)], secrets: [name], asking: true) else { return false }
        secretsToEnterAgain.remove(name)
        return true
    }

    /// The longest text a setting holds, in characters: the contract's `plugins/settings-kind`.
    static let settingTextLimit = 65536

    /// Sends the secret `name` that the owner chose in the file at `url`, read as UTF-8 and not kept.
    ///
    /// A file that is not a regular file, is not text, is longer than a setting holds, or cannot be read sends nothing,
    /// and ``settingProblems`` says so. Nothing is read before the owner is known to be allowed to send it.
    @discardableResult
    func sendSecret(_ name: String, fileAt url: URL) async -> Bool {
        guard canManage else {
            problem = .notPermitted(InstancePermission.connectorsManage.rawValue)
            return false
        }
        settingProblems[name] = nil
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
            values.isRegularFile == true, let size = values.fileSize
        else {
            settingProblems[name] = Words.secretFileUnreadable.string
            return false
        }
        // A value of the most characters takes at most four bytes for each.
        guard size <= Self.settingTextLimit * 4 else {
            settingProblems[name] = Words.secretFileTooLarge.string
            return false
        }
        guard let data = try? Data(contentsOf: url) else {
            settingProblems[name] = Words.secretFileUnreadable.string
            return false
        }
        guard let text = String(data: data, encoding: .utf8), !data.contains(0) else {
            settingProblems[name] = Words.secretFileNotText.string
            return false
        }
        guard text.unicodeScalars.count <= Self.settingTextLimit else {
            settingProblems[name] = Words.secretFileTooLarge.string
            return false
        }
        return await sendSecret(name, text: text)
    }

    /// Saves one setting the owner chose with a switch or a pop-up, at once, and sends nothing else.
    ///
    /// The rest of the draft stays as typed and unsent. A value the Marfa refuses is never kept, so the control shows the
    /// Marfa's value again; ``settingProblems`` says why, under the row the refusal names, or under this one.
    func changeSetting(_ name: String, to value: String) async {
        guard canManage else { return }
        choosing[name] = value
        defer { if choosing[name] == value { choosing[name] = nil } }
        await sendAtOnce(Self.change(value, kind: settings?.settings.first { $0.name == name }?.kind), for: name)
    }

    /// Removes the value the setting `name` holds, at once, and sends nothing else: a plain setting goes back to its
    /// default, and a secret is gone from the Marfa.
    ///
    /// What the owner typed for the setting goes too, so that no later save puts it back. A refusal is said as for
    /// ``changeSetting(_:to:)``. The secret can be what a vendor's sign-in stored, so the sign-in is read again.
    func removeSetting(_ name: String) async {
        guard canManage else { return }
        problem = nil
        draft.values[name] = nil
        draft.secrets[name] = nil
        secretsToEnterAgain.remove(name)
        if await sendAtOnce(.remove, for: name), signIn != nil { await reloadSignIn() }
    }

    /// Sends `change` alone for the setting `name`, says why under its row when it is refused, and answers whether the
    /// Marfa took it.
    @discardableResult
    private func sendAtOnce(_ change: ConnectorSettingChange, for name: String) async -> Bool {
        settingProblems[name] = nil
        guard let refusal = await changeSettings([name: change]) else {
            // An earlier change of this setting can be refused while this one waits its turn.
            settingProblems[name] = nil
            return true
        }
        let known = Set((settings?.settings ?? []).map(\.name))
        let placed = refusal.rows.filter { known.contains($0.key) }
        if placed.isEmpty {
            settingProblems[name] = refusal.failure.message(keepingDraft: false)
        } else {
            for (row, reason) in placed { settingProblems[row] = reason }
        }
        await context.askForMore(refusal.failure)
        return false
    }

    /// Why the Marfa did not take a change to the settings.
    private struct SettingsRefusal: Sendable {
        let failure: OwnerFailure
        /// The reasons it gave, by the setting each one is about.
        let rows: [String: String]
    }

    /// Sends `changes` once the change before them is answered, keeps the Marfa's answer, and says why it took none of
    /// them, or `nil`.
    ///
    /// Every change this model makes to the settings goes through here, so the Marfa holds what the owner chose last. A
    /// change with no answer holds up the ones after it for ``turnLimit`` at most.
    private func changeSettings(_ changes: [String: ConnectorSettingChange]) async -> SettingsRefusal? {
        let earlier = lastChange
        let turn = Task { () -> SettingsRefusal? in
            if let earlier { _ = await TaskWait.value(of: earlier, within: turnLimit) }
            changesWaiting -= 1
            let name = plugin
            let instance = context.instanceID
            var rows: [String: String] = [:]
            let answer = await context.call { server throws(MarfaError) in
                do throws(MarfaError) {
                    return try await server.changeConnectorSettings(changes, ofPlugin: name, expecting: instance)
                } catch {
                    if case .validation(_, _, let details, let answer) = error {
                        rows = Self.rowErrors(details ?? answer?.details)
                    }
                    throw error
                }
            }
            switch answer {
            case .success(let read):
                settings = read
                return nil
            case .failure(let failure): return SettingsRefusal(failure: failure, rows: rows)
            }
        }
        changesWaiting += 1
        lastChange = turn
        return await turn.value
    }

    /// The reasons of a refusal's `details.errors`, by the setting each one's `path` points at.
    static func rowErrors(_ details: JSONValue?) -> [String: String] {
        var rows: [String: String] = [:]
        for entry in details?.object?["errors"]?.array ?? [] {
            guard let path = entry.object?["path"]?.string, let row = JSONPointer.steps(path).first else { continue }
            rows[row] = rows[row] ?? entry.object?["message"]?.string ?? ""
        }
        return rows
    }

    /// A plain setting's text as the Marfa takes it for a setting of `kind`.
    ///
    /// The Marfa refuses empty text, so an emptied field removes the value and the setting goes back to its default.
    static func change(_ text: String, kind: ConnectorSetting.Kind?) -> ConnectorSettingChange {
        switch kind {
        case .boolean?: return .boolean(text == "true")
        case .choice?: return .text(text)
        case _ where text.isEmpty: return .remove
        case .number?:
            if let whole = Int(text) { return .number(whole) }
            if let number = Double(text) { return .number(number) }
            return .text(text)
        default: return .text(text)
        }
    }

    /// Forgets why the owner's last switches and pop-ups were refused, as the page closes or reads again.
    func clearRefusals() {
        settingProblems = [:]
        kindProblems = [:]
    }

    private func saveSettings(asking: Bool) async -> Bool {
        guard canManage else {
            problem = .notPermitted(InstancePermission.connectorsManage.rawValue)
            return false
        }
        guard !draft.isEmpty else { return true }
        problem = nil
        var changes: [String: ConnectorSettingChange] = [:]
        let known = Dictionary(uniqueKeysWithValues: (settings?.settings ?? []).map { ($0.name, $0) })
        for (name, text) in draft.values { changes[name] = Self.change(text, kind: known[name]?.kind) }
        let secrets = draft.secrets.compactMapValues(Self.trimmedSecret)
        for (name, secret) in secrets { changes[name] = .secret(secret) }
        let sentSecrets = Set(secrets.keys)
        let sentValues = draft.values
        draft.secrets = [:]
        // Only secrets of whitespace were typed: there is nothing to send.
        guard !changes.isEmpty else { return true }
        guard await send(changes, secrets: sentSecrets, asking: asking) else { return false }
        // What the owner typed while the save was under way stays.
        for (name, text) in sentValues where draft.values[name] == text { draft.values[name] = nil }
        secretsToEnterAgain = []
        return true
    }

    /// Sends `changes` and keeps the Marfa's answer.
    ///
    /// A refusal names the `secrets` among them to enter again.
    private func send(_ changes: [String: ConnectorSettingChange], secrets sentSecrets: Set<String>, asking: Bool) async
        -> Bool
    {
        guard let refusal = await changeSettings(changes) else { return true }
        problem = refusal.failure
        secretsToEnterAgain.formUnion(sentSecrets)
        if asking { await context.askForMore(refusal.failure) }
        return false
    }

    // MARK: The Apple bridge's key

    /// Stores the key the Apple bridge made for the plugin in its secret `keySetting`, and the bridge's `port` in
    /// `portSetting` when the connector would use another, in one change, so a refused store changes neither.
    ///
    /// The key is sent once and not kept, whatever the Marfa answers, and no draft or refusal on the page names it.
    /// Answers why the Marfa didn't store it, or `nil` once it did.
    func storeBridgeKey(_ key: String, port: Int, keySetting: String, portSetting: String, defaultPort: Int) async
        -> String?
    {
        guard canManage else {
            return OwnerFailure.notPermitted(InstancePermission.connectorsManage.rawValue).message(keepingDraft: false)
        }
        var changes = [keySetting: ConnectorSettingChange.secret(key)]
        if Self.port(in: settings, portSetting, defaultPort: defaultPort) != port {
            changes[portSetting] = .number(port)
        }
        return await changeSettings(changes)?.failure.message(keepingDraft: false)
    }

    /// The port the connector uses, from its setting `name`, or `nil` while its settings aren't read.
    static func port(in settings: ConnectorSettings?, _ name: String, defaultPort: Int) -> Int? {
        guard let settings else { return nil }
        guard
            case .plain(let value, let defaultValue, let isSet)? = settings.settings.first(where: { $0.name == name })?
                .state
        else { return defaultPort }
        return (isSet ? value : defaultValue)?.number.map { Int($0) } ?? defaultPort
    }

    /// Removes the secret `name` from the Marfa, and answers whether it did.
    func clearSecret(_ name: String) async -> Bool {
        guard canManage else { return false }
        return await changeSettings([name: .remove]) == nil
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

    /// Why the last change to a kind did not happen, by kind, said under its row.
    private(set) var kindProblems: [String: String] = [:]

    /// Changes one kind of the mapping and saves it at once, as a switch or a pop-up does.
    ///
    /// A change the Marfa refuses puts the kind back to what the Marfa holds, and ``kindProblems`` says why. A mapping
    /// changed elsewhere meanwhile is taken as the Marfa holds it now.
    func change(kind name: String, _ edit: (inout ConnectorMappingKind) -> Void) async {
        guard canManage, var draft = mappingDraft, var entry = draft.kinds[name] else { return }
        edit(&entry)
        draft.kinds[name] = entry
        mappingDraft = draft
        kindProblems[name] = nil
        guard !(await saveMapping(asking: true)) else { return }
        let reason = problem?.message(keepingDraft: false)
        problem = nil
        if let current = mappingConflict {
            mapping = current
            mappingBase = current
            mappingDraft = current
            mappingConflict = nil
        } else {
            mappingDraft?.kinds[name] = mapping?.kinds[name]
        }
        kindProblems[name] = reason
    }

    /// Whether a kind of the mapping comes in: a kind the mapping leaves unsaid comes in.
    static func isOn(_ kind: ConnectorMappingKind) -> Bool { kind.enabled ?? true }

    /// Whether a kind's row dims its type and tier pop-ups: it is switched off.
    static func dimsChoices(_ kind: ConnectorMappingKind) -> Bool { !isOn(kind) }

    // MARK: Records already here

    /// How many of the connector's records a rewrite would move onto each kind's type, sending nothing to change.
    private(set) var rewriteCount: ConnectorRewrite?

    /// Counts the records already here that the mapping in force would move, and asks nothing to change.
    @discardableResult
    func countRewrite() async -> ConnectorRewrite? {
        let answer = await rewrite(dryRun: true)
        rewriteCount = answer
        return answer
    }

    /// Asks the connector to move the records already here onto the types the mapping now gives them.
    @discardableResult
    func applyRewrite() async -> ConnectorRewrite? {
        let answer = await rewrite(dryRun: false)
        if answer != nil {
            rewriteCount = nil
            await reloadControl()
        }
        return answer
    }

    /// The records a rewrite would move, in all.
    static func movedCount(_ rewrite: ConnectorRewrite) -> Int { rewrite.kinds.values.reduce(0) { $0 + $1.count } }

    private func rewrite(dryRun: Bool) async -> ConnectorRewrite? {
        guard canManage else { return nil }
        problem = nil
        let name = plugin
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.rewriteConnectorItems(ofPlugin: name, dryRun: dryRun, expecting: instance)
        }) {
        case .success(let answer): return answer
        case .failure(let failure):
            problem = failure
            await context.askForMore(failure)
            return nil
        }
    }

    private func reloadControl() async {
        let name = plugin
        if case .success(let read) = await context.call({ server throws(MarfaError) in
            try await server.connectorControl(ofPlugin: name)
        }) {
            control = read
        }
    }

    // MARK: Previews

    /// Asks the connector to show how one kind lands under the mapping as it stands on the page.
    ///
    /// The connector answers when it next runs; ``refreshPreviews()`` reads its answer.
    func preview(kind name: String) async {
        guard canManage else { return }
        problem = nil
        let entry = mappingDraft?.kinds[name]
        let plugin = plugin
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.createMappingPreview(ofPlugin: plugin, kind: name, mapping: entry, expecting: instance)
        }) {
        case .success(let preview):
            previews.removeAll { $0.id == preview.id }
            previews.append(preview)
        case .failure(let failure):
            problem = failure
            await context.askForMore(failure)
        }
    }

    /// Reads the previews again, for the answers the connector has given since.
    func refreshPreviews() async {
        guard canManage else { return }
        let name = plugin
        if case .success(let read) = await context.call({ server throws(MarfaError) in
            try await server.mappingPreviews(ofPlugin: name)
        }) {
            previews = read
        }
    }
}

/// The connectors of the Marfa and the machines they run on.
@MainActor @Observable
final class ConnectorsModel: OwnerDraftHolding {
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var connectors: [Connector] = []
    private(set) var hosts: [ConnectorHost] = []
    /// Each connector's controls, by plugin name, as ``reloadControls(for:)`` last read them.
    private(set) var controls: [String: ConnectorControl] = [:]
    /// Each connector's settings and sign-in, which say what it still needs of the owner on the Marfa, by plugin name,
    /// as ``reloadControls(for:)`` last read them.
    private(set) var reads: [String: ConnectorReads] = [:]
    private(set) var problem: OwnerFailure?
    /// The name the owner typed for a new host.
    var hostName = ""

    private let context: OwnerContext
    private var pages: [String: ConnectorModel] = [:]
    private var slot = DraftSlot()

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

    /// The page of one connector where one is open, without making one.
    func openModel(forPlugin name: String) -> ConnectorModel? { pages[name] }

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
        if load != .loaded { load = .loading }
        switch await context.call({ server throws(MarfaError) in try await server.connectors() }) {
        case .success(let read):
            connectors = read.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            load = .loaded
        case .failure(let failure):
            load = load.after(failure)
            return
        }
        await reloadHosts()
    }

    /// Reads the controls, settings and sign-in of the connectors of `plugins`, so a list can say which are paused
    /// and what each needs next.
    ///
    /// A connector whose service declares no sign-in is refused one, which leaves it needing none. A read that fails
    /// keeps what the last one found.
    func reloadControls(for plugins: [String]) async {
        guard canManage else { return }
        for name in plugins {
            let control = await context.call { server throws(MarfaError) in
                try await server.connectorControl(ofPlugin: name)
            }
            guard case .success(let read) = control else { continue }
            controls[name] = read
            let settings = await context.call { server throws(MarfaError) in
                try await server.connectorSettings(ofPlugin: name)
            }
            let signIn = await context.call { server throws(MarfaError) -> ConnectorSignInStatus? in
                do throws(MarfaError) {
                    return try await server.connectorSignIn(ofPlugin: name)
                } catch {
                    guard case .signInNotDeclared = error.connectorRefusal else { throw error }
                    return nil
                }
            }
            guard case .success(let settings) = settings, case .success(let signIn) = signIn else { continue }
            reads[name] = ConnectorReads(settings: settings, signIn: signIn)
        }
    }

    /// The registration of the connector that reads `source`, or `nil` while it has not registered.
    func registration(ofSource source: String) -> Connector? {
        connectors.first { $0.source == source }
    }

    /// Reads the hosts again, which is all the Hosts page needs besides the plugins.
    func reloadHosts() async {
        guard canManage else { return }
        if hosts.isEmpty, load == .notLoaded { load = .loading }
        switch await readHosts() {
        case .success(let read):
            hosts = read.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            if load != .loaded { load = .loaded }
        case .failure(let failure):
            if hosts.isEmpty { load = load.after(failure) }
        }
    }

    // MARK: Hosts

    /// The one-time link the owner gives a machine's host program, shown once and never kept past the page.
    ///
    /// It works once, for 15 minutes.
    private(set) var link: ConnectorHostLink?
    /// What the last removal of a host revoked and left on no host.
    private(set) var hostRemoval: ConnectorHostRemoval?
    /// Why a change to a host or a connector's host did not happen, by host ID or plugin name, said under its row.
    private(set) var rowProblems: [String: String] = [:]

    var hasUnsavedDraft: Bool { !hostName.trimmingCharacters(in: .whitespaces).isEmpty }

    func registerDrafts() { slot.register("New host", holder: self, in: context) }

    @discardableResult func unregisterDrafts() -> Task<Void, Never>? { slot.unregister(from: context) }

    /// A host is added only when the owner asks, so a name typed and not added is reported, never sent unasked.
    func saveDraft() async -> OwnerFailure? {
        guard hasUnsavedDraft else { return nil }
        return .rejected(Words.draftHostNotMade.string)
    }

    /// Adds a host for a machine with the name the owner typed, and shows its one-time link.
    ///
    /// The name stays as typed when the Marfa refuses, or the owner doesn't confirm it is them. Canceling its task makes
    /// no host while the owner confirms; a host the Marfa was already making shows in the list, without its link.
    @discardableResult
    func addHost(confirmingWith session: WebAuthenticationSession?) async -> Bool {
        let name = hostName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return false }
        let made = await makeLink(confirmingWith: session) { server, instance throws(MarfaError) in
            try await server.createConnectorHost(named: name, expecting: instance)
        }
        if made { hostName = "" }
        return made
    }

    /// Makes a host a new one-time link, which ends any link not yet used.
    ///
    /// Using it revokes the host's key.
    @discardableResult
    func newLink(for host: ConnectorHost, confirmingWith session: WebAuthenticationSession?) async -> Bool {
        rowProblems[host.id] = nil
        let id = host.id
        let made = await makeLink(confirmingWith: session) { server, instance throws(MarfaError) in
            try await server.createConnectorHostLink(id: id, expecting: instance)
        }
        if !made, let failure = problem {
            rowProblems[id] = failure.message
            problem = nil
        }
        return made
    }

    /// Opens the Add Host sheet with no failure left from an action before it.
    func beginAddHost() { problem = nil }

    /// Closes the Add Host sheet unsent: the name typed and any failure go with it.
    func cancelAddHost() {
        hostName = ""
        problem = nil
    }

    private func makeLink(
        confirmingWith session: WebAuthenticationSession?,
        _ work: @escaping @Sendable (Server, String?) async throws(MarfaError) -> ConnectorHostLink
    ) async -> Bool {
        guard canManage else { return false }
        problem = nil
        let instance = context.instanceID
        let answer = await context.callConfirming(with: session) { server throws(MarfaError) in
            try await work(server, instance)
        }
        if !Task.isCancelled {
            switch answer {
            case .success(let made): link = made
            case .failure(let failure):
                problem = failure
                await context.askForMore(failure)
                return false
            }
        }
        // The Marfa may have made the host of a canceled add too, so the list shows what it holds. The read is a task of
        // its own, because a sheet that goes meanwhile cancels this one.
        await Task { await reloadHosts() }.value
        return !Task.isCancelled
    }

    /// Forgets the note of the last host removed.
    func clearHostRemoval() { hostRemoval = nil }

    /// Forgets the link once the owner has copied it or closed it.
    func forgetLink() { link = nil }

    /// Removes a host: its key and every connector key it made are revoked, and its connectors run on no host.
    @discardableResult
    func remove(_ host: ConnectorHost) async -> ConnectorHostRemoval? {
        guard canManage else { return nil }
        rowProblems[host.id] = nil
        let id = host.id
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.deleteConnectorHost(id: id, expecting: instance)
        }) {
        case .success(let removal):
            hostRemoval = removal
            hosts.removeAll { $0.id == id }
            await reloadHosts()
            return removal
        case .failure(let failure):
            if failure.isGone {
                hosts.removeAll { $0.id == id }
            } else {
                rowProblems[id] = failure.message
            }
            await context.askForMore(failure)
            return nil
        }
    }

    /// Forgets why the last change to a host or a connector's host was refused, and where a connector was put while
    /// this Mac's host installed.
    func clearRowProblem(_ id: String) {
        rowProblems[id] = nil
        movedWhileInstalling[id] = nil
    }

    /// The host a plugin's connector runs on, or `nil` for none.
    func host(ofPlugin name: String) -> ConnectorHost? {
        hosts.first { $0.connectors.contains { $0.plugin == name } }
    }

    /// Whether moving a plugin's connector to `destination` (`nil` for none) revokes a key: the host it runs on now
    /// made one, and the move takes it elsewhere.
    func moveRevokesKey(ofPlugin name: String, to destination: String?) -> Bool {
        guard let current = host(ofPlugin: name), current.id != destination else { return false }
        return current.connectors.contains { $0.plugin == name && $0.keyMinted }
    }

    /// The host each plugin's connector was put on while Run on This Mac installed this Mac's host, by plugin.
    private(set) var movedWhileInstalling: [String: String] = [:]

    /// The plugins whose Run on This Mac is under way.
    private var runningOnThisMac: Set<String> = []

    /// Whether Run on This Mac is under way for the plugin `name`.
    func isRunningOnThisMac(_ name: String) -> Bool { runningOnThisMac.contains(name) }

    /// Runs a plugin's connector on this Mac's host: installs and links one first when this Mac has none, then
    /// assigns the connector to it, once at a time for each plugin.
    ///
    /// A host this Mac cannot link, or a connector the owner put on another host while the install ran, assigns
    /// nothing; ``movedWhileInstalling`` keeps the other host. The install runs in `host`, so leaving the page does not
    /// stop it, and it can have the owner confirm it's them through `session`.
    @discardableResult
    func runOnThisMac(
        plugin name: String, host: any ThisMacConnectorHost, confirmingWith session: WebAuthenticationSession?
    ) async -> Bool {
        guard canManage, !runningOnThisMac.contains(name) else { return false }
        runningOnThisMac.insert(name)
        defer { runningOnThisMac.remove(name) }
        clearRowProblem(name)
        let before = self.host(ofPlugin: name)?.id
        guard let id = await host.link(confirmingWith: session) else { return false }
        await reloadHosts()
        let now = self.host(ofPlugin: name)?.id
        if now == id { return true }
        guard now == before else {
            movedWhileInstalling[name] = now
            return false
        }
        return await assign(plugin: name, toHost: id) != nil
    }

    /// Runs a plugin's connector on another host, or on none with `nil`.
    ///
    /// A key the former host made is revoked, and the new host makes its own. A refusal leaves the connector where the
    /// Marfa has it, and ``rowProblems`` says why.
    @discardableResult
    func assign(plugin name: String, toHost destination: String?) async -> ConnectorAssignment? {
        guard canManage else { return nil }
        clearRowProblem(name)
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.assignConnector(ofPlugin: name, toHost: destination, expecting: instance)
        }) {
        case .success(let assignment):
            await reloadHosts()
            return assignment
        case .failure(let failure):
            rowProblems[name] = failure.message
            await context.askForMore(failure)
            await reloadHosts()
            return nil
        }
    }
}

/// One connector's settings and sign-in as a list read them.
struct ConnectorReads: Sendable {
    let settings: ConnectorSettings
    /// `nil` for a connector whose service declares no sign-in.
    let signIn: ConnectorSignInStatus?

    /// What the connector still needs of the owner on the Marfa, but for the settings in `filled`.
    func gaps(leavingOut filled: Set<String> = []) -> ConnectorGaps {
        .of(settings: settings, signIn: signIn, leavingOut: filled)
    }
}
