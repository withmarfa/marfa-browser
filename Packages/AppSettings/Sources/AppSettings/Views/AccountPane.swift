import AppKit
import AuthenticationServices
import BrowserCore
import BrowserDesign
import SwiftUI
import UniformTypeIdentifiers

/// The Marfa the app is signed in to, what it may do there, and what this Mac keeps of it.
struct AccountPane: View {
    @Bindable var model: AccountPaneModel
    @Bindable var preferences: AppPreferences
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    var body: some View {
        SettingsPage {
            if let account = model.account {
                marfa(account)
                files
                copy(account)
            } else {
                SettingsSection {
                    Text(Words.notOpen.string)
                        .textStyle(.body)
                        .foregroundStyle(DesignColor.textSecondary)
                        .settingsRow()
                }
            }
        }
        .task { await model.refresh() }
        .onChange(of: model.account) { old, new in
            Task { await model.accountChanged(from: old, to: new) }
        }
        // The app gives the open Marfa each new limit, which trims the cache, so this measures what it leaves.
        .onChange(of: preferences.fileCacheLimit) {
            Task { await model.measure() }
        }
        .alert(Words.clearTitle.string, isPresented: $model.confirmingClear) {
            Button(Words.clear.string, role: .destructive) { Task { await model.clearNow() } }
            Button(Words.cancel.string, role: .cancel) {}
        } message: {
            Text(Words.clearOfflineMessage.string)
        }
        // A quit answers Cancel here rather than being refused without a word.
        .dialogPreventsAppTermination(false)
    }

    // MARK: Marfa

    private func marfa(_ account: AccountState) -> some View {
        SettingsSection(title: Words.marfa.string) {
            SettingsRow(title: Words.address.string, note: addressLine(account)) {
                HStack(spacing: Spacing.step8) {
                    SettingsValue(account.host)
                    SettingsButton(Words.signOut.string) { Task { await model.signOut() } }
                        .disabled(model.isAllowing || account.isAllowingMore)
                }
            }
            SettingsRow(
                title: Words.permissions.string, note: model.allowProblem ?? permissionsLine(account.permissions),
                isError: model.allowProblem != nil
            ) {
                HStack(spacing: Spacing.step8) {
                    if let permissions = account.permissions {
                        SettingsValue(
                            permissions.held == permissions.total
                                ? Words.allPermissions(permissions.total)
                                : Words.somePermissions(permissions.held, of: permissions.total))
                        if permissions.canAllowMore {
                            SettingsButton(Words.allowMore.string, isProminent: true) {
                                Task { await model.allowMore(using: webAuthenticationSession) }
                            }
                            .disabled(model.isAllowing || account.isAllowingMore || account.isSigningOut)
                        }
                    } else if model.isRefreshing {
                        Spinner(label: Words.loading.string)
                    }
                }
            }
            SettingsRow(title: Words.unsentChanges.string, note: unsentLine(account)) {
                SettingsValue(account.unsent > 0 ? Words.changes(account.unsent) : Words.noChanges.string)
            }
        }
    }

    private func addressLine(_ account: AccountState) -> String? {
        guard let name = account.username else {
            return switch account.reach {
            case .reachable: account.version.map(Words.marfaVersion)
            case .connecting: Words.connecting.string
            case .unreachable: Words.cantReach.string
            case .signInRefused: Words.signInRefused.string
            }
        }
        return switch account.reach {
        case .reachable: account.version.map { Words.signedInAs(name, version: $0) } ?? Words.signedInAs(name)
        case .connecting: Words.signedInAsConnecting(name)
        case .unreachable: Words.signedInAsCantReach(name)
        case .signInRefused: Words.signedInAsRefused(name)
        }
    }

    private func permissionsLine(_ permissions: AccountPermissions?) -> String? {
        guard let permissions else { return nil }
        guard permissions.isShort else { return Words.everyPermission.string }
        guard !permissions.notAllowed.isEmpty else { return Words.signInLacksItemAccess.string }
        let list = permissions.notAllowed.formatted(.list(type: .or))
        return switch (permissions.holder, permissions.lacksItemAccess) {
        case (.key, false): Words.keyDoesNotAllow(list)
        case (.key, true): Words.keyDoesNotAllowNorItems(list)
        case (.signIn, false): Words.signInDoesNotAllow(list)
        case (.signIn, true): Words.signInDoesNotAllowNorItems(list)
        }
    }

    /// Which unsent changes the Marfa didn't take, and when the rest send.
    private func unsentLine(_ account: AccountState) -> String? {
        let othersWait = account.unsent > account.stuck && account.reach != .reachable
        guard account.stuck > 0 else { return othersWait ? Words.sendWhenReachable(account.host) : nil }
        if account.stuck == account.unsent { return Words.notTakenAll.string }
        return othersWait
            ? Words.notTaken(account.stuck, othersSendWhenReachable: account.host) : Words.notTaken(account.stuck)
    }

    // MARK: Downloaded Files

    private var files: some View {
        SettingsSection(title: Words.downloadedFiles.string, caption: Words.downloadedFilesNote.string) {
            SettingsPopUpRow(
                title: Words.keepOpenedFiles.string, selection: $preferences.fileCacheLimit,
                choices: FileCacheLimit.choices,
                name: \.title)
            SettingsRow(title: Words.attachments.string) {
                Size(bytes: model.sizes.attachments, isMeasuring: model.isMeasuring)
            }
            SettingsRow(title: Words.openedFiles.string, note: model.filesProblem, isError: model.filesProblem != nil) {
                HStack(spacing: Spacing.step8) {
                    Size(bytes: model.sizes.opened, isMeasuring: model.isMeasuring)
                    SettingsButton(Words.clear.string) { Task { await model.clear() } }
                        .disabled(model.isClearing || (model.sizes.opened ?? 0) == 0)
                }
            }
        }
    }

    // MARK: This Mac's Copy

    private func copy(_ account: AccountState) -> some View {
        SettingsSection(title: Words.thisMacsCopy.string, caption: Words.thisMacsCopyNote.string) {
            SettingsRow(
                title: Words.spaceUsed.string, note: model.copySize.map { Words.spaceUsedNote(items: $0.items) }
            ) {
                Size(bytes: model.copySize?.bytes, isMeasuring: model.isMeasuringCopy)
            }
            SettingsRow(
                title: Words.downloadAgain.string, note: downloadLine(account),
                secondNote: account.download == .startsOver ? account.fill.map(Self.progress) : nil,
                isError: downloadFailed(account)
            ) {
                HStack(spacing: Spacing.step8) {
                    if account.download == .running || account.fill != nil {
                        Spinner(label: Words.downloading.string)
                    }
                    if account.download == .running {
                        SettingsButton(Words.cancel.string) { Task { await model.cancelDownload() } }
                    } else {
                        SettingsButton(Words.download.string) { model.downloadAgain() }
                            .disabled(!model.canDownloadAgain)
                    }
                }
            }
            SettingsRow(title: Words.exportEverything.string, note: exportLine, isError: exportFailed) {
                HStack(spacing: Spacing.step8) {
                    if model.export == .running || model.export == .waiting {
                        Spinner(label: Words.exporting.string)
                        SettingsButton(Words.cancel.string) { model.cancelExport() }
                    } else {
                        if case .finished(let file) = model.export {
                            SettingsButton(Words.showInFinder.string) {
                                NSWorkspace.shared.activateFileViewerSelecting([file])
                            }
                        }
                        SettingsButton(Words.export.string) { Task { await chooseAndExport() } }
                            .disabled(!model.canReachMarfa)
                    }
                }
            }
            SettingsRow(
                title: Words.exportAutomatically.string, note: scheduleLine, secondNote: lastExportLine,
                isError: scheduleFailed,
                cutsNoteInMiddle: !scheduleFailed
            ) {
                HStack(spacing: Spacing.step8) {
                    if model.isExportingAutomatically {
                        Spinner(label: Words.exporting.string)
                        SettingsButton(Words.cancel.string) { model.cancelAutomaticExport() }
                    }
                    SettingsPopUp(
                        title: Words.exportAutomatically.string,
                        selection: Binding(
                            get: { model.interval },
                            set: { interval in Task { await model.choose(interval, chooseFolder: chooseFolder) } })
                    ) {
                        ForEach(ExportInterval.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }
            }
        }
    }

    private func downloadFailed(_ account: AccountState) -> Bool {
        if case .failed = account.download { true } else { false }
    }

    /// What a download does, how far one has come, whoever started it, or why the last one stopped.
    private func downloadLine(_ account: AccountState) -> String {
        switch account.download {
        case .failed(let reason): reason
        case .startsOver: Words.downloadStartsOver.string
        case .idle where !account.isFilling: model.marfaUnavailable ?? Words.downloadNote.string
        case .idle, .running: account.fill.map(Self.progress) ?? Words.downloading.string
        }
    }

    /// "1,200 of 4,800 items", or the items so far where the Marfa did not count them.
    private static func progress(_ fill: CatchUp) -> String {
        guard let expected = fill.expected else { return Words.itemCount(fill.have) }
        return String(localized: DesignWords.catchUp(fill.have, of: expected))
    }

    private var scheduleFailed: Bool { model.scheduleProblem != nil || model.folderMissing }

    /// Why exports on their own stopped, or the folder they go to.
    private var scheduleLine: String? {
        if let problem = model.scheduleProblem { return problem }
        if model.folderMissing { return Words.folderMissing.string }
        guard model.interval != .never, let folder = model.folder else { return nil }
        return folder.path(percentEncoded: false)
    }

    /// When the open Marfa last exported on its own, in the Mac's date style, or nothing when it never did.
    private var lastExportLine: String? {
        model.lastExport.map(Words.lastExported)
    }

    private var exportFailed: Bool {
        if case .failed = model.export { true } else { false }
    }

    private var exportLine: String? {
        switch model.export {
        case .failed(let reason): reason
        case .finished(let file): Words.exportedTo(file.lastPathComponent)
        case .waiting: Words.exportWaits.string
        case .idle, .running: model.marfaUnavailable
        }
    }

    private func chooseAndExport() async {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = model.suggestedName()
        panel.allowedContentTypes = UTType(filenameExtension: "tar").map { [$0] } ?? []
        panel.canCreateDirectories = true
        guard await panel.begin() == .OK, let destination = panel.url else { return }
        model.startExport(to: destination)
    }

    private func chooseFolder() async -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = Words.chooseFolder.string
        panel.prompt = Words.choose.string
        guard await panel.begin() == .OK else { return nil }
        return panel.url
    }
}

/// A size in bytes, as the Mac writes it, that counts to each new value.
///
/// A size not measured is never zero: it is a small spinner while a measure runs, and empty otherwise.
private struct Size: View {
    let bytes: Int64?
    let isMeasuring: Bool

    var body: some View {
        if let bytes {
            SettingsValue(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                .contentTransition(.numericText())
                .animation(.default, value: bytes)
        } else if isMeasuring {
            Spinner(label: Words.measuring.string)
        }
    }
}

private struct Spinner: View {
    let label: String

    var body: some View {
        ProgressView()
            .controlSize(.small)
            .accessibilityLabel(label)
    }
}
