import AuthenticationServices
import BrowserCore
import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI

/// The Marfa's own settings: grouped, searchable and each with a typed control.
///
/// A change the Marfa refuses returns with its reason under the row, and the text the owner typed stays in the field.
struct SettingsPage: View {
    let surface: OwnerSurface
    @State private var query = ""
    @State private var find = PageFind()
    @Environment(\.findTarget) private var findTarget

    var body: some View {
        let settings = surface.models.settings
        OwnerPageView(
            surface: surface, page: .settings, hasContent: settings.listing != nil,
            load: settings.load, reload: settings.reload
        ) {
            MarfaHead(Text(Words.sectionSettings.string)) {
                PageSearchField(text: $query, prompt: Words.settingsSearch.string, focusRequests: find.requests)
                    .scaledFrame(width: ControlWidth.text)
            }
        } content: {
            let groups = Self.groups(settings.listing?.settings ?? [], matching: query)
            if groups.isEmpty, !query.isEmpty {
                EmptyState(
                    Text(Words.settingsNoMatch.string),
                    actionTitle: Text(Words.settingsClearSearch.string),
                    actionSymbol: nil
                ) {
                    query = ""
                }
            }
            ForEach(groups, id: \.group) { group in
                SurfaceSection(Text(Self.title(of: group.group))) {
                    ForEach(group.entries, id: \.key) { entry in
                        SettingRow(settings: settings, entry: entry)
                    }
                }
            }
        }
        .onAppear { findTarget?.show(find) }
        .onDisappear { findTarget?.remove(find) }
    }

    /// The settings in each section, in section order, that match the words typed.
    ///
    /// Every word typed must match a setting's key or description.
    static func groups(
        _ entries: [SettingEntry], matching query: String
    ) -> [(group: SettingGroup, entries: [SettingEntry])] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        let matching = entries.filter { entry in
            words.allSatisfy { word in
                entry.key.localizedCaseInsensitiveContains(word)
                    || entry.description.localizedCaseInsensitiveContains(word)
            }
        }
        return SettingGroup.allCases.compactMap { group in
            let inGroup =
                matching
                .filter { SettingKeys.group(for: $0.key) == group }
                .sorted { $0.key < $1.key }
            return inGroup.isEmpty ? nil : (group, inGroup)
        }
    }

    static func title(of group: SettingGroup) -> String {
        switch group {
        case .general: Words.settingsGroupGeneral.string
        case .retention: Words.settingsGroupRetention.string
        case .reading: Words.settingsGroupReading.string
        case .access: Words.settingsGroupAccess.string
        case .other: Words.sectionOther.string
        }
    }
}

/// One setting: its label (the server's own words, with its key in a tip), its control, and any refusal under it.
///
/// A field shows what the owner typed, held by the model, and otherwise what the Marfa holds, so a value that arrives
/// after the page does is shown at once. What is typed is sent on Return or when the field loses focus. Only Return, or
/// Confirm under a refusal that offers it, has the owner confirm it is them: a field loses focus as the owner goes to
/// another page, where a sheet would show over a page it says nothing about.
struct SettingRow: View {
    let settings: SettingsModel
    let entry: SettingEntry
    @FocusState private var focused: Bool
    @Environment(\.webAuthenticationSession) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step4) {
            SurfaceRow(Text(marfaWords: entry.description)) {
                control
            }
            .help(Text(verbatim: entry.key))
            if let refusal = settings.refusals[entry.key] {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.step8) {
                    Text(verbatim: refusal.message(keepingDraft: settings.drafts[entry.key] != nil))
                        .textStyle(.callout)
                        .foregroundStyle(DesignColor.needsYou)
                    if settings.offersConfirmation(entry.key) {
                        CommandButton(isSmall: true, action: send) { Text(Words.actionConfirm.string) }
                            .ownerWriteControl(needs: .configManage)
                    }
                }
            }
        }
    }

    @ViewBuilder private var control: some View {
        switch SettingKeys.control(for: entry.key) {
        case .bool(let key):
            Toggle(
                isOn: Binding(
                    get: { settings.value(key) ?? false },
                    set: { value in
                        Task { await settings.setSwitch(key, to: value, confirmingWith: session) }
                    })
            ) {
                EmptyView()
            }
            .labelsHidden()
            .accessibilityLabel(Text(marfaWords: entry.description))
            .ownerWriteControl(needs: .configManage)
        case .int:
            HStack(spacing: Spacing.step8) {
                TextField(settings.heldText(entry.key), text: draftText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: ControlWidth.text)
                    .focused($focused)
                    .onSubmit(send)
                    .onChange(of: focused) { _, now in if !now { leave() } }
                    .accessibilityLabel(Text(marfaWords: entry.description))
                    .ownerWriteControl(needs: .configManage)
                Text(verbatim: SettingKeys.unit(for: entry.key).map(Self.word(for:)) ?? "")
                    .foregroundStyle(DesignColor.textSecondary)
                    .scaledFrame(width: ControlWidth.unit, alignment: .leading)
            }
        case .string(let key) where key.isSecret:
            HStack(spacing: Spacing.step8) {
                Text(verbatim: settings.isSet(key) ? Words.settingsSecretSet.string : Words.settingsSecretNotSet.string)
                    .foregroundStyle(DesignColor.textSecondary)
                // A secret is never read back: the field takes a new one, and clears as soon as it is sent.
                SecureField("", text: draftText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: ControlWidth.text)
                    .focused($focused)
                    .onSubmit(send)
                    .onChange(of: focused) { _, now in if !now { leave() } }
                    .accessibilityLabel(Text(marfaWords: entry.description))
                    .ownerWriteControl(needs: .configManage)
            }
        case .string:
            TextField(settings.heldText(entry.key), text: draftText)
                .textFieldStyle(.roundedBorder)
                .frame(width: ControlWidth.text)
                .focused($focused)
                .onSubmit(send)
                .onChange(of: focused) { _, now in if !now { leave() } }
                .accessibilityLabel(Text(marfaWords: entry.description))
                .ownerWriteControl(needs: .configManage)
        case .readOnly:
            Text(verbatim: Self.readOnlyText(entry.value))
                .foregroundStyle(DesignColor.textSecondary)
        }
    }

    /// The text the field shows, held by the model, so a value that arrives later is shown in a field not yet typed in.
    private var draftText: Binding<String> {
        let name = entry.key
        return Binding(
            get: { settings.shownText(name) },
            set: { settings.typeDraft($0, for: name) })
    }

    /// Sends what the owner typed for this setting, and has them confirm it is them when the Marfa asks.
    ///
    /// The model keeps the text if the Marfa refuses.
    private func send() {
        let name = entry.key
        Task { await settings.sendDraft(name, confirmingWith: session) }
    }

    /// Sends what the owner typed for this setting as the field loses focus, with no sheet.
    ///
    /// While the row offers Confirm…, the text is unchanged since the Marfa refused it, so a send that does not ask
    /// would only be refused again, and would hold the setting while Confirm… asks.
    private func leave() {
        let name = entry.key
        guard !settings.offersConfirmation(name) else { return }
        Task { await settings.sendDraft(name, asking: false) }
    }

    static func word(for unit: SettingUnit) -> String {
        switch unit {
        case .days: Words.settingsUnitDays.string
        case .hours: Words.settingsUnitHours.string
        case .seconds: Words.settingsUnitSeconds.string
        case .bytes: Words.settingsUnitBytes.string
        }
    }

    /// A plain value is shown as it is; a list or a decimal is said to be changed on the command line.
    static func readOnlyText(_ value: JSONValue) -> String {
        if let text = value.string { return text }
        if let number = value.integer { return String(number) }
        return Words.settingsReadOnly.string
    }
}
