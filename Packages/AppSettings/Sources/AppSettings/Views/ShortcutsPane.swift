import BrowserCore
import BrowserDesign
import SwiftUI

/// Every command of the app with the field that records its shortcut, and the actions that work in any app.
///
/// A shortcut another command or action holds is put to the person in an alert. One the Mac keeps is not: the field
/// goes on recording and a line under the row says what the Mac uses it for. A change reaches the menus at once, since
/// they read the same store, and stays on this Mac. The search field at the top of the page filters by name and by keys.
struct ShortcutsPane: View {
    @State private var recording: ShortcutRecording
    @State private var confirmsRestore = false
    @State private var query = ""

    init(store: ShortcutStore) {
        _recording = State(initialValue: ShortcutRecording(store: store))
    }

    private var store: ShortcutStore { recording.store }

    var body: some View {
        let actions = store.actions(matching: query)
        let sections = store.sections(matching: query)
        SettingsPage {
            SettingsSearchField(text: $query, prompt: DesignWords.search.string)
            if actions.isEmpty && sections.isEmpty {
                EmptyState(Text(Words.noResults))
                    .frame(maxWidth: .infinity, minHeight: Metrics.windowHeight / 2)
            }
            if !actions.isEmpty {
                SettingsSection(title: Words.anywhereTitle, caption: Words.anywhereNote) {
                    ForEach(actions) { action in
                        ShortcutRow(recording: recording, slot: .anywhere(action))
                    }
                }
            }
            ForEach(sections) { section in
                SettingsSection(title: section.title) {
                    ForEach(section.commands) { command in
                        ShortcutRow(recording: recording, slot: .command(command))
                    }
                }
            }
        }
        .onDisappear { recording.stop() }
        .scrollEdgeEffectStyle(.hard, for: .bottom)
        .safeAreaBar(edge: .bottom) {
            HStack {
                Button(Words.restoreDefaults) { confirmsRestore = true }
                    .disabled(!store.hasChanges)
                Spacer()
            }
            .padding(.horizontal, Spacing.pageMargin)
            .padding(.vertical, Spacing.step8)
        }
        .alert(Words.restoreTitle, isPresented: $confirmsRestore) {
            Button(Words.restoreDefaults) {
                recording.stop()
                store.restoreDefaults()
            }
            Button(Words.cancel, role: .cancel) {}
        } message: {
            Text(Words.restoreMessage)
        }
        // A quit answers Cancel here rather than being refused without a word.
        .dialogPreventsAppTermination(false)
        .alert(
            recording.notice?.title ?? "",
            isPresented: Binding {
                recording.notice != nil
            } set: {
                if !$0 { recording.dismissNotice() }
            },
            presenting: recording.notice
        ) { _ in
            Button(Words.replace) { recording.confirmReplace() }
            Button(Words.cancel, role: .cancel) {}
        } message: { notice in
            Text(notice.message)
        }
        .dialogPreventsAppTermination(false)
    }
}

/// One row: the slot's name, its field, and the line under it when there is one.
private struct ShortcutRow: View {
    let recording: ShortcutRecording
    let slot: ShortcutStore.Slot
    @State private var isHovered = false

    var body: some View {
        let line = recording.line(for: slot)
        SettingsRow(title: slot.title, note: line?.text, isError: line?.isError ?? false) {
            ShortcutField(
                title: slot.title,
                keys: recording.store.shortcut(for: slot).map { ShortcutRules.display($0) },
                isRecording: recording.isRecording(slot),
                isRowHovered: isHovered,
                start: { recording.start(slot) },
                stop: { recording.stop() },
                record: { recording.record($0, for: slot) },
                clear: { recording.clear(slot) })
        }
        .onHover { isHovered = $0 }
    }
}
