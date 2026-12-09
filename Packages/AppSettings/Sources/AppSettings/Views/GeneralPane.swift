import BrowserCore
import BrowserDesign
import ItemLinks
import SwiftUI

/// The app's version and updates, how it opens, and whether saved web pages load pictures from websites.
struct GeneralPane: View {
    @Bindable var preferences: AppPreferences
    let links: OpenLinksModel
    let updates: (any UpdateControl)?

    var body: some View {
        SettingsPage {
            SettingsSection {
                SettingsRow(title: AppVersion.line(), note: updates?.availableVersion.map { Words.versionReady($0) }) {
                    if let updates {
                        HStack(spacing: Spacing.step8) {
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
                    SettingsToggleRow(
                        title: Words.updateAutomatically, note: Words.updateAutomaticallyNote,
                        isOn: updatesAutomatically(updates))
                    SettingsToggleRow(
                        title: Words.betaVersions, note: Words.betaVersionsNote, isOn: betaVersions(updates))
                }
            }
            SettingsSection(title: Words.opening) {
                SettingsPopUpRow(
                    title: Words.startWith, selection: $preferences.startingPlace, choices: StartingPlace.allCases,
                    name: \.title)
                SettingsPopUpRow(
                    title: Words.openAnItem, selection: $preferences.itemOpening, choices: ItemOpening.choices,
                    name: \.title)
                OpenLinksRow(model: links)
            }
            SettingsSection(title: Words.privacy) {
                SettingsPopUpRow(
                    title: Words.loadPictures, note: Words.loadPicturesNote, selection: $preferences.webPictures,
                    choices: WebPictureLoading.allCases, name: \.title)
            }
        }
    }

    private func updatesAutomatically(_ updates: any UpdateControl) -> Binding<Bool> {
        Binding(get: { updates.updatesAutomatically }, set: { updates.updatesAutomatically = $0 })
    }

    private func betaVersions(_ updates: any UpdateControl) -> Binding<Bool> {
        Binding(get: { updates.betaVersions }, set: { updates.betaVersions = $0 })
    }
}
