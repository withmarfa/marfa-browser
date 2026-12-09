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
                copy
            } else {
                SettingsSection {
                    Text(Words.notOpen)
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
        .alert(Words.clearTitle, isPresented: $model.confirmingClear) {
            Button(Words.clear, role: .destructive) { Task { await model.clearNow() } }
            Button(Words.cancel, role: .cancel) {}
        } message: {
            Text(Words.clearOfflineMessage)
        }
        // A quit answers Cancel here rather than being refused without a word.
        .dialogPreventsAppTermination(false)
    }

    // MARK: Marfa

    private func marfa(_ account: AccountState) -> some View {
        SettingsSection(title: Words.marfa) {
            SettingsRow(title: Words.address, note: addressLine(account)) {
                HStack(spacing: Spacing.step8) {
                    SettingsValue(account.host)
                    SettingsButton(Words.signOut) { Task { await model.signOut() } }
                        .disabled(model.isAllowing || account.isAllowingMore)
                }
            }
            SettingsRow(
                title: Words.permissions, note: model.allowProblem ?? permissionsLine(account.permissions),
                isError: model.allowProblem != nil
            ) {
                HStack(spacing: Spacing.step8) {
                    if let permissions = account.permissions {
                        SettingsValue(
                            permissions.held == permissions.total
                                ? Words.allPermissions(permissions.total)
                                : Words.somePermissions(permissions.held, of: permissions.total))
                        if permissions.canAllowMore {
                            SettingsButton(Words.allowMore, isProminent: true) {
                                Task { await model.allowMore(using: webAuthenticationSession) }
                            }
                            .disabled(model.isAllowing || account.isAllowingMore || account.isSigningOut)
                        }
                    } else if model.isRefreshing {
                        Spinner(label: Words.loading)
                    }
                }
            }
            SettingsRow(title: Words.unsentChanges, note: unsentLine(account)) {
                SettingsValue(account.unsent > 0 ? Words.changes(account.unsent) : Words.noChanges)
            }
        }
    }

    private func addressLine(_ account: AccountState) -> String? {
        let reach: String? =
            switch account.reach {
            case .reachable: account.version.map(Words.marfaVersion)
            case .connecting: Words.connecting
            case .unreachable: Words.cantReach
            case .signInRefused: Words.signInRefused
            }
        let parts = [account.username.map(Words.signedInAs), reach].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    private func permissionsLine(_ permissions: AccountPermissions?) -> String? {
        guard let permissions else { return nil }
        guard permissions.isShort else { return Words.everyPermission }
        var lines: [String] = []
        if !permissions.notAllowed.isEmpty {
            let list = permissions.notAllowed.formatted(.list(type: .or))
            lines.append(permissions.holder == .key ? Words.keyDoesNotAllow(list) : Words.signInDoesNotAllow(list))
        }
        if permissions.lacksItemAccess { lines.append(Words.signInLacksItemAccess) }
        return lines.joined(separator: " ")
    }

    /// Which unsent changes the Marfa didn't take, and when the rest send.
    private func unsentLine(_ account: AccountState) -> String? {
        var lines: [String] = []
        if account.stuck > 0 {
            lines.append(account.stuck == account.unsent ? Words.notTakenAll : Words.notTaken(account.stuck))
        }
        if account.unsent > account.stuck, account.reach != .reachable {
            lines.append(
                account.stuck > 0
                    ? Words.othersSendWhenReachable(account.host) : Words.sendWhenReachable(account.host))
        }
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }

    // MARK: Downloaded Files

    private var files: some View {
        SettingsSection(title: Words.downloadedFiles, caption: Words.downloadedFilesNote) {
            SettingsPopUpRow(
                title: Words.keepOpenedFiles, selection: $preferences.fileCacheLimit, choices: FileCacheLimit.choices,
                name: \.title)
            SettingsRow(title: Words.attachments) {
                Size(bytes: model.sizes.attachments, isMeasuring: model.isMeasuring)
            }
            SettingsRow(title: Words.openedFiles, note: model.filesProblem, isError: model.filesProblem != nil) {
                HStack(spacing: Spacing.step8) {
                    Size(bytes: model.sizes.opened, isMeasuring: model.isMeasuring)
                    SettingsButton(Words.clear) { Task { await model.clear() } }
                        .disabled(model.isClearing || (model.sizes.opened ?? 0) == 0)
                }
            }
        }
    }

    // MARK: This Mac's Copy

    private var copy: some View {
        SettingsSection(title: Words.thisMacsCopy, caption: Words.thisMacsCopyNote) {
            SettingsRow(title: Words.spaceUsed, note: model.copySize.map { Words.spaceUsedNote(items: $0.items) }) {
                Size(bytes: model.copySize?.bytes, isMeasuring: model.isMeasuringCopy)
            }
            SettingsRow(title: Words.exportEverything, note: exportLine, isError: exportFailed) {
                HStack(spacing: Spacing.step8) {
                    if model.export == .running || model.export == .waiting {
                        Spinner(label: Words.exporting)
                        SettingsButton(Words.cancel) { model.cancelExport() }
                    } else {
                        if case .finished(let file) = model.export {
                            SettingsButton(Words.showInFinder) {
                                NSWorkspace.shared.activateFileViewerSelecting([file])
                            }
                        }
                        SettingsButton(Words.export) { Task { await chooseAndExport() } }
                            .disabled(!model.canReachMarfa)
                    }
                }
            }
            SettingsRow(
                title: Words.exportAutomatically, note: scheduleLine, secondNote: lastExportLine,
                isError: scheduleFailed,
                cutsNoteInMiddle: !scheduleFailed
            ) {
                HStack(spacing: Spacing.step8) {
                    if model.isExportingAutomatically {
                        Spinner(label: Words.exporting)
                        SettingsButton(Words.cancel) { model.cancelAutomaticExport() }
                    }
                    SettingsPopUp(
                        title: Words.exportAutomatically,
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

    private var scheduleFailed: Bool { model.scheduleProblem != nil || model.folderMissing }

    /// Why exports on their own stopped, or the folder they go to.
    private var scheduleLine: String? {
        if let problem = model.scheduleProblem { return problem }
        if model.folderMissing { return Words.folderMissing }
        guard model.interval != .never, let folder = model.folder else { return nil }
        return folder.path(percentEncoded: false)
    }

    /// When the open Marfa last exported on its own, in the Mac's date style, or nothing when it never did.
    private var lastExportLine: String? {
        model.lastExport.map { Words.lastExported($0.formatted(date: .abbreviated, time: .shortened)) }
    }

    private var exportFailed: Bool {
        if case .failed = model.export { true } else { false }
    }

    private var exportLine: String? {
        switch model.export {
        case .failed(let reason): reason
        case .finished(let file): Words.exportedTo(file.lastPathComponent)
        case .waiting: Words.exportWaits
        case .idle, .running: model.exportUnavailable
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
        panel.message = Words.chooseFolder
        panel.prompt = Words.choose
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
            Spinner(label: Words.measuring)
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
