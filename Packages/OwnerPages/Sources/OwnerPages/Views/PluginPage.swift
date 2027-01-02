import AuthenticationServices
import BrowserCore
import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI

/// One installed plugin: how it stands and what it needs next, where its connector runs, its settings, sign-in, where
/// its records land and its runs, its types, and the way to remove it.
///
/// The sections run in the order the plugin's needs are met, and the line under the status names the first unmet one.
struct PluginPage: View {
    /// A move of the connector, with what the owner is asked before it is made.
    private struct PendingMove: Hashable {
        let move: ConnectorMove
        let question: String
    }

    let surface: OwnerSurface
    let name: String
    @State private var removing = false
    /// A move of the connector that waits for the owner to agree to what it asks.
    @State private var pendingMove: PendingMove?
    /// What a rewrite of the records already here would move, while the owner decides.
    @State private var pendingRewrite: ConnectorRewrite?
    /// The secret settings the owner chose to type again.
    @State private var replacing: Set<String> = []
    /// The secret setting the owner chose to remove, while they decide.
    @State private var removingSecret: ConnectorSetting?
    /// Whether the last sign-in address the server gave was refused, so the Sign In row says why it did not open.
    @State private var signInRefused = false
    @Environment(\.openURL) private var openURL
    @Environment(\.webAuthenticationSession) private var session

    private var plugin: Plugin? { surface.models.plugins.installed.first { $0.name == name } }

    var body: some View {
        let plugins = surface.models.plugins
        let connector = surface.models.connectors.openModel(forPlugin: name)
        OwnerPageView(
            surface: surface, page: .plugins, hasContent: plugin != nil, load: plugins.load,
            reload: reload
        ) {
            head(connector)
        } content: {
            if let plugin {
                refusals(plugin)
                if plugin.connector != nil, let connector {
                    status(plugin, connector)
                    WhereItRunsSection(
                        surface: surface, plugin: plugin, connector: connector, choose: choose,
                        runOnThisMac: runOnThisMac)
                    if let bridged = surface.pluginBridge(of: plugin, settings: connector.settings) {
                        AppleBridgeSection(surface: surface, plugin: plugin, connector: connector, facts: bridged)
                    }
                    settingsSection(connector)
                    signInSection(plugin, connector)
                    mappingSection(plugin, connector)
                    previewsSection(plugin, connector)
                    PluginRunsSection(connector: connector, filled: filledSettings)
                }
                typesSection(plugin)
            }
        }
        .task(id: name) {
            // Also while the Marfa isn't answering, when the page opens without reading again.
            clearRefusals()
            if plugin?.connector != nil { _ = surface.models.connectors.model(forPlugin: name) }
        }
        .onChange(of: NeedLine(plugin: name, words: nextNeed(connector))) { earlier, now in
            guard let connector, earlier.plugin == now.plugin,
                PluginNeeds.asksFirstRun(
                    needed: earlier.words, needs: now.words, control: connector.control,
                    hasRun: connector.connector?.lastRun != nil)
            else { return }
            Task { await connector.runNow() }
        }
        .task(id: awaitsRun(connector) ? name : nil) {
            if awaitsRun(connector) { await connector?.follow() }
        }
        .onChange(of: plugin == nil, initial: true) { leaveIfGone() }
        .onDisappear {
            clearRefusals()
            surface.models.connectors.closeModel(forPlugin: name)
        }
        .alert(
            Text(verbatim: Words.removeTitle(plugin?.title ?? name)), isPresented: $removing,
            presenting: plugin
        ) { plugin in
            Button(role: .cancel) {
            } label: {
                Text(BrowserDesign.Words.cancel)
            }
            .keyboardShortcut(.defaultAction)
            Button(role: .destructive) {
                Task { await remove(plugin, settings: connector?.settings) }
            } label: {
                Text(BrowserDesign.Words.remove)
            }
        } message: { plugin in
            let revokes = surface.removalRevokes(plugin, settings: connector?.settings)
            Text(
                verbatim: [PluginRemovalWords.alert(for: plugin), revokes ? Words.removeBridgeRevokes.string : nil]
                    .compactMap(\.self).joined(separator: " "))
        }
        .dialogPreventsAppTermination(false)
        .alert(
            Text(verbatim: Words.removeTitle(removingSecret?.label ?? "")), isPresented: isRemovingSecret,
            presenting: removingSecret
        ) { secret in
            Button(role: .cancel) {
            } label: {
                Text(BrowserDesign.Words.cancel)
            }
            .keyboardShortcut(.defaultAction)
            Button(role: .destructive) {
                Task { await connector?.removeSetting(secret.name) }
            } label: {
                Text(BrowserDesign.Words.remove)
            }
        } message: { secret in
            Text(secret.isRequired ? Words.removeRequiredSecretDetail.string : Words.removeSecretDetail.string)
        }
        .dialogPreventsAppTermination(false)
        .alert(
            Text(Words.moveConnectorTitle.string), isPresented: isMoving, presenting: pendingMove
        ) { pending in
            Button(role: .cancel) {
            } label: {
                Text(BrowserDesign.Words.cancel)
            }
            .keyboardShortcut(.defaultAction)
            Button {
                Task { await move(pending.move) }
            } label: {
                Text(Words.actionMove.string)
            }
        } message: { pending in
            Text(verbatim: pending.question)
        }
        .dialogPreventsAppTermination(false)
        .alert(
            Text(verbatim: rewriteTitle), isPresented: isRewriting, presenting: pendingRewrite
        ) { rewrite in
            if ConnectorModel.movedCount(rewrite) == 0 {
                Button(BrowserDesign.Words.done.string) {}
            } else {
                Button(role: .cancel) {
                } label: {
                    Text(BrowserDesign.Words.cancel)
                }
                Button {
                    Task { await connector?.applyRewrite() }
                } label: {
                    Text(Words.actionApply.string)
                }
                .keyboardShortcut(.defaultAction)
            }
        } message: { rewrite in
            Text(
                verbatim: ConnectorModel.movedCount(rewrite) == 0
                    ? Words.rewriteNothingDetail.string : Words.rewriteDetail.string)
        }
        .dialogPreventsAppTermination(false)
    }

    // MARK: Head

    /// Goes back to the list of installed plugins from the head's trail.
    private func backToPlugins() {
        surface.pluginsPlace = .list
    }

    private func head(_ connector: ConnectorModel?) -> some View {
        let plugins = surface.models.plugins
        return MarfaHead(
            Text(verbatim: plugin?.title ?? name),
            crumb: [Text(Words.sectionPlugins.string), Text(verbatim: plugin?.title ?? name)],
            crumbAction: backToPlugins,
            facts: plugin.map {
                [Text(verbatim: Words.version($0.version.description)), Text(verbatim: Words.by($0.maker))]
            }
                ?? []
        ) {
            Tile(mark: plugin?.mark, fallback: plugin?.connector == nil ? .types : .sync, large: true)
        } controls: {
            if let plugin {
                if plugin.connector != nil, let connector {
                    Group {
                        CommandButton(action: { Task { await connector.runNow() } }) {
                            Text(Words.actionRunNow.string)
                        }
                        .disabled(plugin.connectorHost == nil)
                        .help(Text(verbatim: plugin.connectorHost == nil ? Words.pluginRunsOnNoHost.string : ""))
                        if connector.isPaused {
                            CommandButton(action: { Task { await resume(connector) } }) {
                                Text(Words.actionResume.string)
                            }
                        } else {
                            CommandButton(BrowserDesign.Words.pause, action: { Task { await pause(connector) } })
                        }
                    }
                    .disabled(!connector.canManage || connector.control == nil)
                    .ownerWriteControl(needs: .connectorsManage)
                }
                if plugins.update(for: plugin) != nil {
                    CommandButton(action: { Task { await plugins.update(plugin, confirmingWith: session) } }) {
                        Text(Words.actionUpdate.string)
                    }
                    .disabled(!plugins.allowance.isAllowed || plugins.progress[plugin.name] == .installing)
                    .ownerWriteControl(needing: Self.pluginWriteNeeds(plugin))
                }
                CommandButton(command: .remove, action: { removing = true })
                    .disabled(!plugins.allowance.isAllowed)
                    .ownerWriteControl(needing: Self.pluginWriteNeeds(plugin))
            }
        }
    }

    /// What a plugin needs next, as the page last said it.
    private struct NeedLine: Equatable {
        let plugin: String
        let words: String?
    }

    /// The line that names what the plugin needs next, from the page's own reads, or `nil` when it needs nothing.
    private func nextNeed(_ connector: ConnectorModel?) -> String? {
        guard let plugin, let connector else { return nil }
        return PluginNeeds.next(
            for: plugin, onThisMac: surface.thisMacNeeds(of: plugin, settings: connector.settings),
            gaps: connector.gaps(leavingOut: filledSettings),
            problem: connector.connector?.problems.first?.message)
    }

    private func pageStatus(_ plugin: Plugin, _ connector: ConnectorModel) -> PluginStatus {
        PluginStatus.of(
            plugin, registration: connector.connector, control: connector.control,
            needsOwner: nextNeed(connector) != nil, hasUpdate: surface.models.plugins.update(for: plugin) != nil,
            onPage: true)
    }

    /// Whether the page waits for a run to be reported: the connector's first, or one the owner asked for.
    private func awaitsRun(_ connector: ConnectorModel?) -> Bool {
        guard let plugin, let connector else { return false }
        let status = pageStatus(plugin, connector)
        return status == .waiting || status == .askedToRun
    }

    /// The connector's state and its last run, then what it needs next.
    private func status(_ plugin: Plugin, _ connector: ConnectorModel) -> some View {
        let state = pageStatus(plugin, connector)
        return VStack(alignment: .leading, spacing: Spacing.tight) {
            HStack(spacing: Spacing.step12) {
                RowStatus(Text(verbatim: state.words), tone: state.tone, says: state == .needsYou)
                if state != .waiting {
                    Text(verbatim: Self.lastRun(connector.connector?.lastRun, filled: filledSettings))
                        .textStyle(.callout)
                        .foregroundStyle(DesignColor.textSecondary)
                }
            }
            if let next = nextNeed(connector) {
                RowDetail(Text(verbatim: next), tone: .needsYou)
            }
        }
        .padding(.horizontal, Spacing.textEdge)
    }

    /// Shows every refusal the owner's last change to the plugin met.
    ///
    /// These are a change to its connector, a Runs on move, an Update and a Remove. A plugin without a connector shows
    /// the last two.
    @ViewBuilder private func refusals(_ plugin: Plugin) -> some View {
        let plugins = surface.models.plugins
        let connectors = surface.models.connectors
        let reasons = Self.refusals(
            connector: connectors.openModel(forPlugin: plugin.name)?.problem?.message(keepingDraft: false),
            move: connectors.rowProblems[plugin.name],
            update: Self.failedReason(plugins.progress[plugin.name]),
            removal: plugins.rowProblems[plugin.name])
        if !reasons.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                ForEach(reasons, id: \.self) { reason in
                    RowDetail(Text(verbatim: reason), tone: .needsYou)
                }
            }
            .padding(.horizontal, Spacing.textEdge)
        }
    }

    static func refusals(connector: String?, move: String?, update: String?, removal: String?) -> [String] {
        [connector, move, update, removal].compactMap(\.self)
    }

    /// The reason an install or update was refused, or `nil` when it was not.
    static func failedReason(_ progress: InstallProgress?) -> String? {
        switch progress {
        case .failed(let reason)?, .refused(let reason)?: reason
        default: nil
        }
    }

    /// "Last run today at 09:00.", or that it failed and why, or that it has not run.
    ///
    /// `filled` holds the settings the page fills, which the reason gives no command-line advice for.
    static func lastRun(_ run: ConnectorRun?, filled: Set<String>) -> String {
        guard let run else { return Words.notRunYet.string }
        let when = Words.when(run.finishedAt)
        switch run.outcome {
        case .failed:
            let reason = run.error.map { Words.reported($0, filled: filled) }
            return [Words.lastRunFailed(when), reason].compactMap(\.self).joined(separator: " ")
        case .succeeded, .other: return Words.lastRunSucceeded(when)
        }
    }

    // MARK: Settings

    /// The settings the Apple bridge fills for this plugin, which the page leaves out of Settings.
    private var filledSettings: Set<String> { surface.bridge.standing(of: name)?.filledSettings ?? [] }

    @ViewBuilder private func settingsSection(_ connector: ConnectorModel) -> some View {
        let filled = filledSettings
        if connector.canManage, let settings = connector.settings?.settings.filter({ !filled.contains($0.name) }),
            !settings.isEmpty
        {
            SurfaceSection(
                Text(Words.headingSettings.string),
                caption: connector.missing.allSatisfy(filled.contains) ? nil : Text(Words.settingsMissingCaption.string)
            ) {
                ForEach(settings) { setting in
                    settingRow(setting, connector)
                }
            }
        }
    }

    @ViewBuilder private func settingRow(_ setting: ConnectorSetting, _ connector: ConnectorModel) -> some View {
        SurfaceRow(Text(verbatim: setting.label)) {
            if let reason = connector.settingProblems[setting.name] {
                RowDetail(Text(verbatim: reason), tone: .needsYou)
            } else if connector.secretsToEnterAgain.contains(setting.name) {
                let again = setting.isMultiline ? Words.secretPasteAgain : Words.secretTypeAgain
                RowDetail(Text(again.string), tone: .needsYou)
            } else if connector.missing.contains(setting.name) {
                RowDetail(Text(Words.settingRequired.string), tone: .needsYou)
            } else if connector.showsDefault(setting) {
                RowDetail(Text(Words.settingUsesDefault.string))
            }
        } trailing: {
            settingControl(setting, connector)
                .ownerWriteControl(needs: .connectorsManage)
        }
        .fillingTrailing()
    }

    @ViewBuilder private func settingControl(_ setting: ConnectorSetting, _ connector: ConnectorModel) -> some View {
        switch setting.state {
        case .secret(let state) where setting.isMultiline:
            MultilineSecretControls(
                setting: setting, state: state, connector: connector, remove: { removingSecret = setting })
        case .secret(let state):
            HStack(spacing: Spacing.step8) {
                if replacing.contains(setting.name) {
                    SecureField(
                        Words.secretPrompt.string,
                        text: Binding(
                            get: { connector.draft.secrets[setting.name] ?? "" },
                            set: { connector.draft.secrets[setting.name] = $0 })
                    )
                    .textFieldStyle(.roundedBorder)
                    .scaledFrame(width: ControlWidth.text)
                    .onSubmit { Task { await saveSecret(setting, connector) } }
                    CommandButton(
                        isSmall: true, minimumWidth: 0, action: { Task { await saveSecret(setting, connector) } }
                    ) {
                        Text(Words.actionSave.string)
                    }
                } else {
                    Text(verbatim: Self.secretWords(state))
                        .textStyle(.callout)
                        .foregroundStyle(state == .unreadable ? DesignColor.needsYou : DesignColor.textSecondary)
                    CommandButton(isSmall: true, action: { replacing.insert(setting.name) }) {
                        Text(state == .set ? Words.actionReplace.string : Words.actionSet.string)
                    }
                    if state != .unset {
                        CommandButton(command: .remove, isSmall: true, action: { removingSecret = setting })
                    }
                }
            }
        case .plain(let value, let defaultValue, let isSet):
            HStack(spacing: Spacing.step8) {
                if isSet {
                    CommandButton(isSmall: true, action: { Task { await connector.removeSetting(setting.name) } }) {
                        Text(defaultValue == nil ? Words.actionClear.string : Words.actionUseDefault.string)
                    }
                }
                plainControl(setting, value: value ?? defaultValue, defaultValue: defaultValue, connector)
            }
        }
    }

    @ViewBuilder private func plainControl(
        _ setting: ConnectorSetting, value: JSONValue?, defaultValue: JSONValue?, _ connector: ConnectorModel
    ) -> some View {
        let held = Self.text(value)
        let typed = Binding(
            get: { connector.draft.values[setting.name] ?? held },
            set: { connector.typeDraft($0, for: setting.name, holding: held) })
        switch setting.kind {
        case .boolean:
            Toggle(
                isOn: Binding(
                    get: { connector.choosing[setting.name].map { $0 == "true" } ?? (value?.bool ?? false) },
                    set: { on in
                        Task { await connector.changeSetting(setting.name, to: on ? "true" : "false") }
                    })
            ) { EmptyView() }
            .toggleStyle(.switch)
            .labelsHidden()
            .accessibilityLabel(Text(verbatim: setting.label))
        case .choice(let choices):
            PopUp(
                Text(verbatim: setting.label),
                selection: Binding(
                    get: { connector.choosing[setting.name] ?? Self.text(value) },
                    set: { choice in
                        Task { await connector.changeSetting(setting.name, to: choice) }
                    })
            ) {
                ForEach(choices, id: \.self) { choice in Text(verbatim: choice).tag(choice) }
            }
        case .text where setting.isMultiline:
            MultilineSettingField(
                label: setting.label, text: typed,
                onLeave: { Task { await connector.saveSetting(setting.name) } })
        case .text, .number, .other:
            LineSettingField(
                label: setting.label, prompt: Self.text(defaultValue), text: typed,
                onSubmit: { Task { await connector.saveSettings() } },
                onLeave: { Task { await connector.saveSetting(setting.name) } })
        }
    }

    /// A plain setting's value as the field shows it.
    static func text(_ value: JSONValue?) -> String {
        switch value {
        case .string(let text)?: text
        case .integer(let number)?: String(number)
        case .number(let number)?: number.formatted(.number.grouping(.never))
        case .bool(let on)?: on ? "true" : "false"
        default: ""
        }
    }

    /// Whether a secret holds a value, which is all the page ever says of it.
    static func secretWords(_ state: ConnectorSetting.SecretState) -> String {
        switch state {
        case .set: Words.secretSet.string
        case .unset: Words.secretNotSet.string
        case .unreadable: Words.secretUnreadable.string
        }
    }

    // MARK: Sign-in

    @ViewBuilder private func signInSection(_ plugin: Plugin, _ connector: ConnectorModel) -> some View {
        if let status = connector.signIn, connector.canManage {
            SurfaceSection(Text(Words.headingSignIn.string)) {
                SurfaceRow(
                    Text(verbatim: Words.signInTo(plugin.connector?.sourceName ?? plugin.title))
                ) {
                    RowStatus(
                        Text(verbatim: Self.signInWords(status.state)), tone: Self.signInTone(status.state),
                        says: Self.signInTone(status.state) == .needsYou)
                    if signInRefused {
                        RowDetail(Text(Words.signInAddressRefused.string), tone: .needsYou)
                    }
                } trailing: {
                    CommandButton(isSmall: true, action: { Task { await signIn(connector) } }) {
                        Text(Words.actionSignIn.string)
                    }
                    .ownerWriteControl(needs: .connectorsManage)
                }
            }
        }
    }

    static func signInWords(_ state: ConnectorSignInStatus.State) -> String {
        switch state {
        case .signedIn: Words.signInSignedIn.string
        case .pending: Words.signInWaiting.string
        case .failed: Words.signInFailed.string
        case .expired: Words.signInExpired.string
        case .notStarted, .other: Words.signInRequired.string
        }
    }

    static func signInTone(_ state: ConnectorSignInStatus.State) -> RowStatusTone {
        switch state {
        case .signedIn: .quiet
        case .pending: .working
        case .failed, .expired, .notStarted, .other: .needsYou
        }
    }

    // MARK: Where records land

    @ViewBuilder private func mappingSection(_ plugin: Plugin, _ connector: ConnectorModel) -> some View {
        if connector.canManage, let draft = connector.mappingDraft {
            SurfaceSection(
                Text(Words.headingWhereRecordsLand.string),
                caption: connector.control.map { $0.pendingRewrites > 0 } == true
                    ? Text(Words.rewriteWaitingCaption.string) : nil,
                action: Text(Words.actionApplyToRecordsHere.string),
                onAction: canApplyToRecords(connector) ? { @MainActor in askRewrite(connector) } : nil
            ) {
                ForEach(Self.kindNames(plugin, draft), id: \.self) { kind in
                    if let entry = draft.kinds[kind] {
                        mappingRow(kind, entry, plugin, connector)
                    }
                }
            }
        }
    }

    /// The kinds in the order the connector declares them, then any other the mapping holds.
    static func kindNames(_ plugin: Plugin, _ mapping: ConnectorMapping) -> [String] {
        let declared = plugin.connector?.kinds.map(\.name) ?? []
        let others = mapping.kinds.keys.filter { !declared.contains($0) }.sorted()
        return declared.filter { mapping.kinds[$0] != nil } + others
    }

    private func mappingRow(
        _ kind: String, _ entry: ConnectorMappingKind, _ plugin: Plugin, _ connector: ConnectorModel
    ) -> some View {
        let dims = ConnectorModel.dimsChoices(entry)
        let declared = plugin.connector?.kinds.first { $0.name == kind }?.type
        return SurfaceRow(Text(verbatim: Self.kindTitle(kind))) {
            if let reason = connector.kindProblems[kind] {
                RowDetail(Text(verbatim: reason), tone: .needsYou)
            } else if dims {
                RowDetail(Text(Words.kindNotBroughtIn.string))
            }
        } trailing: {
            HStack(spacing: Spacing.step8) {
                PopUp(
                    Text(Words.labelType.string),
                    selection: Binding(
                        get: { entry.targetType ?? declared ?? "" },
                        set: { type in Task { await connector.change(kind: kind) { $0.targetType = type } } }),
                    width: .full
                ) {
                    ForEach(typeChoices(including: [entry.targetType, declared]), id: \.id) { choice in
                        Text(verbatim: choice.title).tag(choice.id)
                    }
                }
                .scaledFrame(maxWidth: ControlWidth.text)
                PopUp(
                    Text(Words.labelTier.string),
                    selection: Binding(
                        get: { Self.tierChoice(entry.tier) },
                        set: { tier in
                            Task {
                                await connector.change(kind: kind) { $0.tier = tier == "library" ? .library : .feed }
                            }
                        })
                ) {
                    Text(BrowserDesign.Words.feed).tag("feed")
                    Text(BrowserDesign.Words.library).tag("library")
                }
                .disabled(dims)
            }
            .disabled(dims)
            .ownerWriteControl(needs: .connectorsManage)
            Toggle(
                isOn: Binding(
                    get: { ConnectorModel.isOn(entry) },
                    set: { on in Task { await connector.change(kind: kind) { $0.enabled = on } } })
            ) { EmptyView() }
            .toggleStyle(.switch)
            .labelsHidden()
            .accessibilityLabel(Text(verbatim: Self.kindTitle(kind)))
            .ownerWriteControl(needs: .connectorsManage)
        }
        .fillingTrailing()
    }

    /// What removing or updating a plugin writes: its bundle needs `schema.write`, and its connector registration
    /// `connectors.manage` as well.
    static func pluginWriteNeeds(_ plugin: Plugin) -> [InstancePermission] {
        plugin.connector == nil ? [.schemaWrite] : [.schemaWrite, .connectorsManage]
    }

    /// "Copies of pages" from `copies_of_pages`: the kind's name as words, first letter capitalised.
    static func kindTitle(_ kind: String) -> String {
        let words = kind.replacing("_", with: " ").replacing("-", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    static func tierChoice(_ tier: ConnectorMappingTier?) -> String {
        tier == .library ? "library" : "feed"
    }

    /// The types a kind can land as: the Marfa's, with the kind's own and its current type first where the list lacks them.
    private func typeChoices(including ids: [String?]) -> [(id: String, title: String)] {
        let rows = surface.models.types.rows.map { (id: $0.id, title: $0.title) }
        let known = Set(rows.map(\.id))
        var extra: [(id: String, title: String)] = []
        for id in ids.compactMap(\.self) where !known.contains(id) && !extra.contains(where: { $0.id == id }) {
            extra.append((id: id, title: id))
        }
        return extra + rows
    }

    // MARK: Previews

    @ViewBuilder private func previewsSection(_ plugin: Plugin, _ connector: ConnectorModel) -> some View {
        if connector.canManage, let draft = connector.mappingDraft {
            SurfaceSection(Text(Words.headingPreviews.string), caption: Text(Words.previewCaption.string)) {
                SurfaceRow(Text(Words.previewRow.string)) {
                    Menu {
                        ForEach(Self.kindNames(plugin, draft), id: \.self) { kind in
                            Button(Self.kindTitle(kind)) { Task { await connector.preview(kind: kind) } }
                        }
                    } label: {
                        Text(Words.actionPreview.string)
                    }
                    .menuStyle(.button)
                    .fixedSize()
                    .disabled(plugin.connectorHost == nil)
                    .help(Text(verbatim: plugin.connectorHost == nil ? Words.previewNoHost.string : ""))
                    .ownerWriteControl(needs: .connectorsManage)
                }
                ForEach(connector.previews.sorted { $0.createdAt > $1.createdAt }) { preview in
                    SurfaceRow(Text(verbatim: Self.kindTitle(preview.kind))) {
                        RowDetail(
                            Text(verbatim: Self.previewLine(preview, filled: filledSettings)),
                            tone: preview.status == .failed ? .needsYou : .quiet)
                    } trailing: {
                        if preview.status == .pending { RowStatus(Text(Words.previewWaiting.string), tone: .working) }
                    }
                }
            }
        }
    }

    /// What a preview found: the type and title the item would land with, why it failed, or that it waits.
    static func previewLine(_ preview: ConnectorPreview, filled: Set<String>) -> String {
        switch preview.status {
        case .ready:
            guard let result = preview.result else { return Words.previewNoRecord.string }
            return Words.previewLands(result.type, result.title ?? "")
        case .failed: return preview.error.map { Words.reported($0, filled: filled) } ?? Words.previewFailed.string
        case .pending, .other: return Words.previewAsked(Words.when(preview.createdAt))
        }
    }

    // MARK: Types

    @ViewBuilder private func typesSection(_ plugin: Plugin) -> some View {
        if !plugin.types.isEmpty {
            let titles = Dictionary(
                surface.models.types.rows.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
            SurfaceSection(
                BrowsePluginsPage.heading(Words.headingTypes.string, count: plugin.types.count),
                caption: Text(Words.typesStayCaption.string)
            ) {
                ForEach(plugin.types, id: \.self) { id in
                    SurfaceRow(Text(verbatim: titles[id] ?? id), detail: titles[id] == nil ? nil : Text(verbatim: id)) {
                        RowTile(.types)
                    } trailing: {
                        EmptyView()
                    }
                }
            }
        }
    }

    // MARK: Acting

    private var isMoving: Binding<Bool> {
        Binding(get: { pendingMove != nil }, set: { if !$0 { pendingMove = nil } })
    }

    private var isRemovingSecret: Binding<Bool> {
        Binding(get: { removingSecret != nil }, set: { if !$0 { removingSecret = nil } })
    }

    private var isRewriting: Binding<Bool> {
        Binding(get: { pendingRewrite != nil }, set: { if !$0 { pendingRewrite = nil } })
    }

    private var rewriteTitle: String {
        guard let pendingRewrite else { return "" }
        let count = ConnectorModel.movedCount(pendingRewrite)
        switch count {
        case 0: return Words.rewriteNothingTitle.string
        case 1: return Words.rewriteOneTitle.string
        default: return Words.rewriteTitle(count)
        }
    }

    /// Moves the connector to the host with this ID, or to none with `""`.
    private func choose(_ destination: String) {
        ask(destination.isEmpty ? .noHost : .host(destination))
    }

    /// Runs the connector on this Mac's host; the host is installed and linked first when this Mac has none.
    private func runOnThisMac() {
        ask(.thisMac)
    }

    /// Makes `move`, asking first when ``OwnerSurface/moveQuestion(of:to:settings:)`` has something to ask.
    private func ask(_ move: ConnectorMove) {
        let settings = surface.models.connectors.openModel(forPlugin: name)?.settings
        if let plugin, let question = surface.moveQuestion(of: plugin, to: move, settings: settings) {
            pendingMove = PendingMove(move: move, question: question)
        } else {
            Task { await self.move(move) }
        }
    }

    private func move(_ move: ConnectorMove) async {
        let connectors = surface.models.connectors
        switch move {
        case .thisMac: return await surface.runOnThisMac(plugin: name, confirmingWith: session)
        case .host(let id): await connectors.assign(plugin: name, toHost: id)
        case .noHost: await connectors.assign(plugin: name, toHost: nil)
        }
        await connectors.openModel(forPlugin: name)?.reload()
        await surface.models.plugins.refreshInstalled()
    }

    private func pause(_ connector: ConnectorModel) async {
        await connector.pause()
        await surface.models.connectors.reloadControls(for: [name])
    }

    private func resume(_ connector: ConnectorModel) async {
        await connector.resume()
        await surface.models.connectors.reloadControls(for: [name])
    }

    private func saveSecret(_ setting: ConnectorSetting, _ connector: ConnectorModel) async {
        if await connector.saveSecret(setting.name) { replacing.remove(setting.name) }
    }

    /// Whether Apply to Records Already Here may start: the connector can be managed, and the page may write with
    /// `connectors.manage`, the same gate as ``OwnerWriteControl`` draws.
    private func canApplyToRecords(_ connector: ConnectorModel) -> Bool {
        connector.canManage
            && OwnerWriteGate.blockedTip(
                for: surface.access(.plugins), needs: [.connectorsManage], grants: surface.grants) == nil
    }

    /// Counts the records a rewrite would move, then asks the owner before moving them.
    private func askRewrite(_ connector: ConnectorModel) {
        Task { pendingRewrite = await connector.countRewrite() }
    }

    /// Opens the sign-in address the server gives, and only one that is a secure web address; any other is refused and
    /// the row says so.
    private func signIn(_ connector: ConnectorModel) async {
        signInRefused = false
        guard let url = await connector.startSignIn() else { return }
        guard ServerLink.opens(url) else {
            signInRefused = true
            return
        }
        openURL(url)
    }

    private func remove(_ plugin: Plugin, settings: ConnectorSettings?) async {
        if await !surface.removePlugin(plugin, settings: settings) { leaveIfGone() }
    }

    /// Goes back to Plugins once a read shows the plugin is no longer installed, rather than show an empty page.
    private func leaveIfGone() {
        guard plugin == nil, surface.models.plugins.load == .loaded, surface.pluginsPlace == .plugin(name) else {
            return
        }
        surface.models.connectors.closeModel(forPlugin: name)
        surface.pluginsPlace = .list
    }

    /// Forgets the refusals the owner's last changes to this plugin met, so a page opened or read again shows none.
    private func clearRefusals() {
        surface.models.plugins.clearRefusals(ofPlugin: name)
        surface.models.connectors.clearRowProblem(name)
        surface.models.connectors.openModel(forPlugin: name)?.clearRefusals()
    }

    private func reload() async {
        let plugins = surface.models.plugins
        clearRefusals()
        await plugins.reload()
        guard plugin != nil else {
            leaveIfGone()
            return
        }
        await surface.models.types.reload()
        guard plugin?.connector != nil else { return }
        await surface.thisMacHost.read()
        await surface.bridge.read()
        let connectors = surface.models.connectors
        await connectors.reloadHosts()
        let connector = connectors.model(forPlugin: name)
        await connector.reload()
        await connector.refreshPreviews()
    }
}
