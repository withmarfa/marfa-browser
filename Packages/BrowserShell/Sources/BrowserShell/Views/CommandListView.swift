import BrowserCore
import SwiftUI

/// The command list: type to run a command or go to a place.
///
/// It is not search, and never reads an item's words.
struct CommandListView: View {
    let model: ShellModel
    @State private var text = ""
    @State private var highlighted: String?
    @FocusState private var focused: Bool

    var body: some View {
        let entries = list.entries(matching: text)
        VStack(spacing: 0) {
            TextField(Words.commandListPrompt, text: $text)
                .textFieldStyle(.plain)
                .font(.title3)
                .padding(14)
                .focused($focused)
                .onSubmit { runHighlighted(in: entries) }
            Divider()
            if entries.isEmpty {
                ContentUnavailableView(Words.noCommands, systemImage: "command")
            } else {
                ScrollViewReader { proxy in
                    List(entries, selection: $highlighted) { entry in
                        HStack {
                            Text(verbatim: entry.title)
                            Spacer(minLength: 0)
                            if let shortcut = entry.shortcut {
                                Text(verbatim: shortcut.display).foregroundStyle(.secondary)
                            } else {
                                Text(verbatim: entry.group).foregroundStyle(.secondary).font(.callout)
                            }
                        }
                        .foregroundStyle(entry.isEnabled ? .primary : .tertiary)
                        .contentShape(Rectangle())
                        .onTapGesture { if entry.isEnabled { model.run(entry) } }
                        .tag(entry.id)
                    }
                    .onChange(of: highlighted) { _, id in if let id { proxy.scrollTo(id) } }
                }
            }
        }
        .frame(width: 520, height: 380)
        .onAppear { focused = true }
        .onChange(of: text) { highlighted = list.entries(matching: text).first?.id }
        .onKeyPress(.downArrow) { move(1, in: entries) }
        .onKeyPress(.upArrow) { move(-1, in: entries) }
        .onExitCommand { model.commandListShown = false }
    }

    private var list: CommandListModel {
        CommandListModel(
            catalog: model.services.commands, types: model.types, views: model.savedViews, tags: model.tags,
            isEnabled: { model.isEnabled($0) }, shortcut: { ShortcutBindings().shortcut(for: $0) })
    }

    private func move(_ delta: Int, in entries: [CommandListEntry]) -> KeyPress.Result {
        guard !entries.isEmpty else { return .handled }
        let current = entries.firstIndex { $0.id == highlighted } ?? (delta > 0 ? -1 : entries.count)
        let next = min(max(current + delta, 0), entries.count - 1)
        highlighted = entries[next].id
        return .handled
    }

    private func runHighlighted(in entries: [CommandListEntry]) {
        let chosen = entries.first { $0.id == highlighted } ?? entries.first
        if let chosen, chosen.isEnabled { model.run(chosen) }
    }
}

/// Asks for the tag to add to the selected items.
struct TagPrompt: View {
    let model: ShellModel
    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(Words.addTagTitle(count: model.targets.count)).font(.headline)
            TextField(Words.tagName, text: $name)
                .focused($focused)
                .onSubmit(add)
            if !suggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(suggestions) { tag in
                            Button(tag.name) { name = tag.name }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                                .controlSize(.small)
                        }
                    }
                }
            }
            HStack {
                Spacer()
                Button(Words.cancel, role: .cancel) { model.tagPromptShown = false }
                    .keyboardShortcut(.cancelAction)
                Button(Words.addTag, action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 360)
        .onAppear { focused = true }
    }

    private var suggestions: [TagUse] {
        let needle = name.lowercased()
        return model.tags.filter { needle.isEmpty || $0.name.lowercased().contains(needle) }.prefix(8).map { $0 }
    }

    private func add() {
        let tag = name
        model.tagPromptShown = false
        Task { await model.addTag(tag) }
    }
}
