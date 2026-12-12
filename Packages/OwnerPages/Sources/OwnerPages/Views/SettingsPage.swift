import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI

/// The Marfa's own settings: grouped, searchable and each with a typed control.
///
/// A change the Marfa refuses returns with its reason under the row.
struct SettingsPage: View {
    let surface: OwnerSurface
    @State private var query = ""

    var body: some View {
        let settings = surface.models.settings
        OwnerPageView(
            surface: surface, page: .settings, width: .yourMarfa, hasContent: settings.listing != nil,
            load: settings.load, reload: settings.reload
        ) {
            MarfaHead(Text(Words.sectionSettings.string)) {
                PageSearchField(text: $query)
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
private struct SettingRow: View {
    let settings: SettingsModel
    let entry: SettingEntry
    @State private var refused: String?
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step4) {
            SurfaceRow(Text(verbatim: entry.description)) {
                control
            }
            .help(Text(verbatim: entry.key))
            if let refused {
                Text(verbatim: refused)
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.needsYou)
            }
        }
        .onAppear(perform: showCurrent)
    }

    @ViewBuilder private var control: some View {
        switch SettingKeys.control(for: entry.key) {
        case .bool(let key):
            Toggle(
                isOn: Binding(
                    get: { settings.value(key) ?? false },
                    set: { value in commit { await settings.set(key, to: value) } })
            ) {
                EmptyView()
            }
            .labelsHidden()
            .ownerWriteControl(needs: .configManage)
        case .int(let key):
            HStack(spacing: Spacing.step8) {
                TextField("", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: ControlWidth.text)
                    .onSubmit { sendNumber(key) }
                    .ownerWriteControl(needs: .configManage)
                if let unit = SettingKeys.unit(for: entry.key) {
                    Text(verbatim: Self.word(for: unit))
                        .foregroundStyle(DesignColor.textSecondary)
                }
            }
        case .string(let key) where key.isSecret:
            HStack(spacing: Spacing.step8) {
                Text(verbatim: settings.isSet(key) ? Words.settingsSecretSet.string : Words.settingsSecretNotSet.string)
                    .foregroundStyle(DesignColor.textSecondary)
                // A secret is never read back: the field takes a new one, and clears as soon as it is sent.
                SecureField("", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: ControlWidth.text)
                    .onSubmit {
                        let value = draft
                        draft = ""
                        commit { await settings.set(key, to: value) }
                    }
                    .ownerWriteControl(needs: .configManage)
            }
        case .string(let key):
            TextField("", text: $draft)
                .textFieldStyle(.roundedBorder)
                .frame(width: ControlWidth.text)
                .onSubmit { commit { await settings.set(key, to: draft) } }
                .ownerWriteControl(needs: .configManage)
        case .readOnly:
            Text(verbatim: Self.readOnlyText(entry.value))
                .foregroundStyle(DesignColor.textSecondary)
        }
    }

    private func showCurrent() {
        switch SettingKeys.control(for: entry.key) {
        case .int(let key): draft = settings.value(key).map(String.init) ?? ""
        case .string(let key) where !key.isSecret: draft = settings.value(key) ?? ""
        default: break
        }
    }

    private func sendNumber(_ key: ConfigKey<Int>) {
        guard let number = Int(draft.trimmingCharacters(in: .whitespaces)) else {
            refused = Words.settingsNotNumber.string
            return
        }
        commit { await settings.change { $0.set(key, to: number) } }
    }

    /// Runs a change, then shows the Marfa's reason under the row if it refused, and clears it if it took the change.
    private func commit(_ change: @escaping @MainActor () async -> Bool) {
        Task { @MainActor in
            if await change() {
                refused = nil
            } else {
                refused = settings.problem.map { $0.message(keepingDraft: false) }
            }
        }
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
