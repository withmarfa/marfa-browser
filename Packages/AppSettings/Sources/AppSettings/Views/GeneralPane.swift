import BrowserCore
import ItemLinks
import SwiftUI

struct GeneralPane: View {
    @Bindable var preferences: AppPreferences
    let links: OpenLinksModel
    let updates: (any UpdateControl)?
    let files: FileCacheModel

    var body: some View {
        Form {
            Section {
                SettingsRow(title: AppVersion.line(), note: updates?.availableVersion.map { Words.versionReady($0) }) {
                    if let updates {
                        HStack(spacing: 8) {
                            Button(Words.checkForUpdates) { updates.checkForUpdates() }
                                .disabled(!updates.canCheckForUpdates)
                            if updates.availableVersion != nil {
                                Button(Words.update) { updates.checkForUpdates() }
                                    .buttonStyle(.borderedProminent)
                                    .disabled(!updates.canCheckForUpdates)
                            }
                        }
                    }
                }
                if let updates {
                    Toggle(
                        Words.updateAutomatically,
                        isOn: Binding {
                            updates.checksAutomatically
                        } set: {
                            updates.checksAutomatically = $0
                        }
                    )
                    .settingsRow()
                    Toggle(
                        isOn: Binding {
                            updates.betaVersions
                        } set: {
                            updates.betaVersions = $0
                        }
                    ) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Words.betaVersions)
                            Text(Words.betaVersionsNote).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    .settingsRow()
                }
            }
            Section(Words.opening) {
                SettingsRow(title: Words.openAnItem) {
                    Picker(Words.openAnItem, selection: $preferences.itemOpening) {
                        ForEach(ItemOpening.choices, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: ControlWidth.popUp)
                }
                OpenLinksRow(model: links)
            }
            Section(Words.storage) {
                SettingsRow(
                    title: Words.openedFiles,
                    note: files.problem ?? (files.isAvailable ? Words.openedFilesNote : Words.openedFilesClosed),
                    isError: files.problem != nil
                ) {
                    HStack(spacing: 8) {
                        if let held = files.heldText { Text(held).foregroundStyle(.secondary) }
                        Button(Words.clear) { Task { await files.clear() } }
                            .disabled(!files.isAvailable || files.isBusy)
                    }
                }
                SettingsRow(title: Words.keepUpTo) {
                    Picker(Words.keepUpTo, selection: $preferences.fileCacheLimit) {
                        ForEach(FileCacheLimit.choices, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: ControlWidth.popUp)
                }
            }
        }
        .formStyle(.grouped)
        .task { await files.refresh() }
        // The app gives the open Marfa each new limit, which trims the cache, so this reads the size it leaves.
        .onChange(of: preferences.fileCacheLimit) {
            Task { await files.refresh() }
        }
    }
}
