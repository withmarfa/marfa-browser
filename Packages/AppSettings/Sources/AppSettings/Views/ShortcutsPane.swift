import BrowserCore
import SwiftUI

/// Every command of the app with the field that records its shortcut.
///
/// A shortcut another command holds is put to the person in an alert, and one the Mac keeps is refused. A change reaches
/// the menus at once, since they read the same store, and stays on this Mac.
struct ShortcutsPane: View {
    @State private var recording: ShortcutRecording
    @State private var confirmsRestore = false

    init(store: ShortcutStore) {
        _recording = State(initialValue: ShortcutRecording(store: store))
    }

    private var store: ShortcutStore { recording.store }

    var body: some View {
        SettingsPage {
            ForEach(store.sections) { section in
                SettingsSection(title: section.title) {
                    ForEach(section.commands) { command in
                        SettingsRow(title: command.title) {
                            ShortcutField(
                                title: command.title,
                                keys: store.shortcut(for: command).map { ShortcutRules.display($0) },
                                isRecording: recording.isRecording(command),
                                start: { recording.start(command) },
                                stop: { recording.stop() },
                                record: { recording.record($0, for: command) },
                                clear: { recording.clear(command) })
                        }
                    }
                }
            }
            SettingsSection {
                Button(Words.restoreDefaults) { confirmsRestore = true }
                    .disabled(!store.hasChanges)
                    .settingsRow()
            }
        }
        .alert(Words.restoreTitle, isPresented: $confirmsRestore) {
            Button(Words.restoreDefaults) { store.restoreDefaults() }
            Button(Words.cancel, role: .cancel) {}
        } message: {
            Text(Words.restoreMessage)
        }
        .alert(
            recording.notice?.title ?? "",
            isPresented: Binding {
                recording.notice != nil
            } set: {
                if !$0 { recording.dismissNotice() }
            },
            presenting: recording.notice
        ) { notice in
            switch notice {
            case .replace:
                Button(Words.replace) { recording.confirmReplace() }
                Button(Words.cancel, role: .cancel) {}
            case .reserved:
                Button(Words.ok, role: .cancel) {}
            }
        } message: { notice in
            Text(notice.message)
        }
    }
}
