import AppKit
import ItemLinks
import SwiftUI

/// The Mac's default app for `marfa://` links.
///
/// It lifts the shape of Marfa for Mac's row: the apps that open the scheme, the one macOS holds, and a refusal read back
/// from macOS after every change.
struct OpenLinksRow: View {
    let model: OpenLinksModel

    var body: some View {
        SettingsRow(title: Words.openLinksIn, note: note, isError: model.refusal != nil) {
            Picker(Words.openLinksIn, selection: selection) {
                if model.apps.isEmpty { Text(Words.noApp).tag(URL?.none) }
                ForEach(model.apps) { app in
                    Label {
                        Text(app.title)
                    } icon: {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path(percentEncoded: false)))
                    }
                    .tag(URL?.some(app.url))
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: ControlWidth.popUp)
            .disabled(model.isChanging || model.apps.isEmpty)
        }
        .onAppear { model.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refresh()
        }
    }

    private var note: String {
        if let refusal = model.refusal {
            return refusal.keptTitle.map { Words.changeRefused(keeping: $0) } ?? Words.couldNotChange
        }
        return model.apps.isEmpty ? Words.noLinkApps : Words.openLinksNote
    }

    /// What macOS holds.
    ///
    /// A choice is sent, and the pop-up moves only when the read-back shows macOS took it.
    private var selection: Binding<URL?> {
        Binding {
            model.current
        } set: { chosen in
            guard let chosen else { return }
            Task { await model.choose(chosen) }
        }
    }
}
