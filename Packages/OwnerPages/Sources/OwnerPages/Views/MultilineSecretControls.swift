import BrowserDesign
import MarfaAPI
import SwiftUI
import UniformTypeIdentifiers

/// What the owner uses to give a connector a secret that spans lines, such as a private key.
///
/// The secret is never drawn: no field shows it, so nothing can read it from the screen or be undone into it. The owner
/// pastes it with the system's Paste button, which sends the text as it arrives, or chooses the file that holds it. The row
/// says only whether it is set.
struct MultilineSecretControls: View {
    let setting: ConnectorSetting
    let state: ConnectorSetting.SecretState
    let connector: ConnectorModel
    /// Asks the owner before the secret is removed.
    let remove: @MainActor () -> Void
    @State private var isChoosingFile = false
    @State private var isSending = false

    var body: some View {
        HStack(spacing: Spacing.step8) {
            Text(verbatim: PluginPage.secretWords(state))
                .textStyle(.callout)
                .foregroundStyle(state == .unreadable ? DesignColor.needsYou : DesignColor.textSecondary)
            PasteButton(payloadType: String.self) { pasted in
                guard let text = pasted.first else { return }
                send { await connector.sendSecret(setting.name, text: text) }
            }
            .buttonBorderShape(.capsule)
            // The system draws the Paste button's words from its control size alone, ignoring any font.
            .interfaceControlSize(isSmall: true)
            CommandButton(isSmall: true, action: { isChoosingFile = true }) {
                Text(Words.actionChooseFile.string)
            }
            if state != .unset { CommandButton(command: .remove, isSmall: true, action: remove) }
        }
        .disabled(isSending)
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.data]) { chosen in
            guard case .success(let file) = chosen else { return }
            send { await connector.sendSecret(setting.name, fileAt: file) }
        }
    }

    private func send(_ sending: @escaping @MainActor () async -> Bool) {
        isSending = true
        Task {
            _ = await sending()
            isSending = false
        }
    }
}
