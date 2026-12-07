import AppKit
import AuthenticationServices
import BrowserCore
import SwiftUI
import UniformTypeIdentifiers

/// The Marfa the app is signed in to, what it may do there, and what this Mac keeps of it.
struct AccountPane: View {
    @Bindable var model: AccountModel
    @Bindable var preferences: AppPreferences
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    var body: some View {
        Form {
            if let account = model.account {
                marfa(account)
                files
                copy(account)
            } else {
                Section {
                    Text(Words.notOpen).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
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
    }

    // MARK: Marfa

    @ViewBuilder private func marfa(_ account: AccountState) -> some View {
        Section(Words.marfa) {
            SettingsRow(title: Words.address, note: addressLine(account)) {
                HStack(spacing: 8) {
                    Text(account.host).foregroundStyle(.secondary)
                    Button(Words.signOut) { Task { await model.signOut() } }
                        .disabled(model.isAllowing || account.isAllowingMore)
                }
            }
            SettingsRow(
                title: Words.permissions, note: model.allowProblem ?? permissionsLine(account.permissions),
                isError: model.allowProblem != nil
            ) {
                HStack(spacing: 8) {
                    if let permissions = account.permissions {
                        Text(
                            permissions.held == permissions.total
                                ? Words.allPermissions(permissions.total)
                                : Words.somePermissions(permissions.held, of: permissions.total)
                        )
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        if permissions.canAllowMore {
                            Button(Words.allowMore) {
                                Task { await model.allowMore(using: webAuthenticationSession) }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(model.isAllowing || account.isAllowingMore || account.isSigningOut)
                        }
                    } else if model.isRefreshing {
                        Spinner(label: Words.loading)
                    }
                }
            }
            SettingsRow(title: Words.unsentChanges, note: unsentLine(account)) {
                Text(account.unsent > 0 ? Words.changes(account.unsent) : Words.noChanges)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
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
        Section {
            SettingsRow(title: Words.keepOpenedFiles) {
                Picker(Words.keepOpenedFiles, selection: $preferences.fileCacheLimit) {
                    ForEach(FileCacheLimit.choices, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: ControlWidth.popUp)
            }
            SettingsRow(title: Words.attachments) {
                Size(bytes: model.sizes.attachments, isMeasuring: model.isMeasuring)
            }
            SettingsRow(title: Words.openedFiles, note: model.filesProblem, isError: model.filesProblem != nil) {
                HStack(spacing: 8) {
                    Size(bytes: model.sizes.opened, isMeasuring: model.isMeasuring)
                    Button(Words.clear) { Task { await model.clear() } }
                        .disabled(model.isClearing || model.sizes.opened == nil)
                }
            }
        } header: {
            Text(Words.downloadedFiles)
        } footer: {
            Text(Words.downloadedFilesNote).font(.callout).foregroundStyle(.secondary)
        }
    }

    // MARK: This Mac's Copy

    @ViewBuilder private func copy(_ account: AccountState) -> some View {
        Section {
            SettingsRow(title: Words.exportEverything, note: exportLine, isError: exportFailed) {
                HStack(spacing: 8) {
                    if model.export == .running || model.export == .waiting {
                        Spinner(label: Words.exporting)
                        Button(Words.cancel) { model.cancelExport() }
                    } else {
                        if case .finished(let file) = model.export {
                            Button(Words.showInFinder) { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                        }
                        Button(Words.export) { Task { await chooseAndExport() } }
                            .disabled(!model.canReachMarfa)
                    }
                }
            }
            LabeledContent {
                HStack(spacing: 8) {
                    if model.isExportingAutomatically {
                        Spinner(label: Words.exporting)
                        Button(Words.cancel) { model.cancelAutomaticExport() }
                    }
                    Picker(
                        Words.exportAutomatically,
                        selection: Binding(
                            get: { model.interval },
                            set: { interval in Task { await model.choose(interval, chooseFolder: chooseFolder) } })
                    ) {
                        ForEach(ExportInterval.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: ControlWidth.popUp)
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Words.exportAutomatically)
                    if let problem = model.scheduleProblem {
                        Text(problem).font(.callout).foregroundStyle(.red)
                    } else if model.folderMissing {
                        Text(Words.folderMissing).font(.callout).foregroundStyle(.red)
                    } else if model.interval != .never, let folder = model.folder {
                        Text(folder.path(percentEncoded: false))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }
            .settingsRow()
        } header: {
            Text(Words.thisMacsCopy)
        } footer: {
            Text(Words.thisMacsCopyNote).font(.callout).foregroundStyle(.secondary)
        }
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
            Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                .monospacedDigit()
                .foregroundStyle(.secondary)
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
