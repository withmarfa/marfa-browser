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
                            SettingsButton(Words.checkForUpdates.string) { updates.checkForUpdates() }
                                .disabled(!updates.canCheckForUpdates)
                            if updates.availableVersion != nil {
                                SettingsButton(Words.update.string, isProminent: true) { updates.checkForUpdates() }
                                    .disabled(!updates.canCheckForUpdates)
                            }
                        }
                    }
                }
                if let updates {
                    SettingsToggleRow(
                        title: Words.updateAutomatically.string, note: Words.updateAutomaticallyNote.string,
                        isOn: updatesAutomatically(updates))
                    SettingsToggleRow(
                        title: Words.betaVersions.string, note: Words.betaVersionsNote.string,
                        isOn: betaVersions(updates))
                }
            }
            SettingsSection(title: Words.opening.string) {
                SettingsPopUpRow(
                    title: Words.startWith.string, selection: $preferences.startingPlace,
                    choices: StartingPlace.allCases,
                    name: \.title)
                SettingsPopUpRow(
                    title: Words.openAnItem.string, selection: $preferences.itemOpening, choices: ItemOpening.choices,
                    name: \.title)
                OpenLinksRow(model: links)
            }
            SettingsSection(title: Words.privacy.string) {
                SettingsPopUpRow(
                    title: Words.loadPictures.string, note: Words.loadPicturesNote.string,
                    selection: $preferences.webPictures,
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
