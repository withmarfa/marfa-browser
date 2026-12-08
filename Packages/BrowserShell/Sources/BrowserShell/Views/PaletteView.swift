import AppKit
import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI

extension View {
    /// Shows the window's palette over this view while it is open, and takes a request to open it from outside the
    /// window, such as Search Items from another app.
    ///
    /// The page behind stays at full strength, with no veil; a click outside the palette closes it.
    func palette(model: ShellModel) -> some View {
        modifier(PaletteHost(model: model))
    }
}

private struct PaletteHost: ViewModifier {
    let model: ShellModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay {
                if model.palette.isShown {
                    GeometryReader { proxy in
                        PaletteLayer(model: model, room: proxy.size)
                    }
                    .transition(.opacity)
                }
            }
            .animation(
                model.palette.changeFades ? PaletteMotion.animation(reduceMotion: reduceMotion) : nil,
                value: model.palette.isShown
            )
            .onChange(of: model.navigation.paletteRequest) { takeRequest() }
            .onAppear { takeRequest() }
    }

    private func takeRequest() {
        if let mode = model.navigation.takePaletteRequest() { model.openPalette(mode) }
    }
}

/// Where the keyboard is while the palette shows.
private enum PaletteFocus: Hashable {
    case field
    case actions
}

/// The palette placed in the window: 12% down, 720 wide or the window less 24 at each side, its list no taller than
/// leaves 24 under it.
private struct PaletteLayer: View {
    let model: ShellModel
    let room: CGSize

    var body: some View {
        let top = (room.height * PartSize.paletteTop).rounded()
        let width = max(0, min(PartSize.palette, room.width - 2 * PartSize.paletteMargin))
        let listHeight = max(
            0, room.height - top - PartSize.paletteField - Spacing.hairline - PartSize.paletteMargin)
        ZStack(alignment: .top) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { model.palette.hide(fading: true) }
                .accessibilityHidden(true)
            PaletteView(model: model, listHeight: listHeight)
                .frame(width: width)
                .padding(.top, top)
        }
    }
}

/// The palette's content: its field, its list, its capsule and the Actions panel, with every key it answers.
struct PaletteView: View {
    let model: ShellModel
    let listHeight: CGFloat
    @FocusState private var focus: PaletteFocus?

    private var palette: PaletteModel { model.palette }

    var body: some View {
        let sections = model.paletteSections
        let entries = sections.flatMap(\.entries)
        let chosen = palette.chosen(in: entries)
        ScrollViewReader { proxy in
            Palette(listHeight: listHeight, showsFoot: chosen != nil) {
                fieldRow
            } content: {
                list(sections, entries: entries, chosen: chosen)
            } foot: {
                if let chosen { bar(for: chosen) }
            } panel: {
                actionsPanel
            }
            .onChange(of: chosen?.id) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
        .defaultFocus($focus, .field)
        .onAppear { focus = .field }
        .onKeyPress(.upArrow) { move(-1, entries) }
        .onKeyPress(.downArrow) { move(1, entries) }
        .onKeyPress(keys: ["p", "n"]) { press in
            guard press.modifiers == .control else { return .ignored }
            return move(press.key == "p" ? -1 : 1, entries)
        }
        .onKeyPress(keys: ["j"]) { press in
            guard press.modifiers == .command else { return .ignored }
            toggleActions()
            return .handled
        }
        .onKeyPress(.return, phases: .down) { press in
            guard press.modifiers == .command, focus == .field else { return .ignored }
            model.openChosenInNewWindow()
            return .handled
        }
        .onExitCommand {
            let closesActions = palette.actionsShown
            palette.escape()
            if closesActions { focus = .field }
        }
        .onChange(of: palette.foundWords) { announceCount() }
    }

    // MARK: The field

    private var fieldRow: some View {
        PaletteFieldRow(
            finding: palette.mode == .items ? .items : .commands, count: palette.count,
            isSearching: palette.isSearching, switchMode: { palette.toggleMode() },
            field: {
                PaletteTextField(
                    text: Binding(get: { palette.text }, set: { palette.type($0) }),
                    prompt: palette.mode == .items ? .searchItemsPrompt : .searchCommandsPrompt
                )
                .focused($focus, equals: .field)
                .onSubmit { model.runChosenPaletteEntry() }
            })
    }

    // MARK: The list

    @ViewBuilder
    private func list(_ sections: [PaletteSection], entries: [PaletteEntry], chosen: PaletteEntry?) -> some View {
        if palette.mode == .items, palette.foundNothing {
            PaletteNothingFound(
                offer: Text(DesignWords.newItemNamed(type: model.newItemTypeName, title: palette.words)),
                make: { model.runChosenPaletteEntry() })
        } else if entries.isEmpty, palette.searchFailed {
            PaletteQuietLine(Text(verbatim: Words.searchFailed))
        } else if entries.isEmpty, !palette.words.isEmpty, !palette.isSearching {
            PaletteQuietLine(Text(DesignWords.noResults))
        } else {
            ForEach(sections) { section in
                PaletteHeading(Text(verbatim: section.heading), isFirst: section.id == sections.first?.id)
                ForEach(section.entries) { entry in
                    row(entry, isChosen: entry.id == chosen?.id)
                        .id(entry.id)
                        .onContinuousHover { phase in
                            if case .active = phase { palette.pointer(at: NSEvent.mouseLocation, over: entry.id) }
                        }
                }
            }
        }
    }

    @ViewBuilder private func row(_ entry: PaletteEntry, isChosen: Bool) -> some View {
        switch entry {
        case .result(let found):
            let words = PaletteResults.words(palette.foundWords ?? "")
            PaletteItemRow(
                icon: model.typeNames.entry(found.row.type)?.icon, family: model.typeNames.family(found.row.type),
                title: PaletteResults.marked(RowText.name(found.row), words), line: line(of: found, words: words),
                feed: found.row.tier == .feed ? Text(DesignWords.feed) : nil,
                when: Text(verbatim: ShellDates.when(found.row.updated)), isChosen: isChosen,
                action: { model.run(entry) })
        case .namedItem(let row):
            PaletteCommandRow(
                icon: .type(icon: model.typeNames.entry(row.type)?.icon, family: model.typeNames.family(row.type)),
                title: Text(verbatim: RowText.name(row)), isChosen: isChosen, action: { model.run(entry) })
        case .command(let command):
            PaletteCommandRow(
                icon: .symbol(PaletteCommands.symbol(of: command)), title: Text(verbatim: command.title),
                shortcut: model.services.shortcut(command)?.keys, isDestructive: PaletteCommands.isDestructive(command),
                isEnabled: model.isEnabled(command), isChosen: isChosen, action: { model.run(entry) })
        case .place(let place, let title):
            PaletteCommandRow(
                icon: icon(of: place), title: Text(verbatim: title), isChosen: isChosen, action: { model.run(entry) })
        case .favourite(_, let isOn):
            PaletteCommandRow(
                icon: .symbol(.star), title: Text(isOn ? DesignWords.removeFromFavourites : .addToFavourites),
                isChosen: isChosen, action: { model.run(entry) })
        }
    }

    /// The line under a result: the words round what was found, or the start of the item's text.
    private func line(of found: FoundItem, words: [String]) -> [MarkedRun]? {
        if let excerpt = found.excerpt, model.services.preferences.showsMatchingLine {
            return PaletteResults.runs(of: excerpt)
        }
        return found.row.preview.map { PaletteResults.marked($0, words) }
    }

    private func icon(of place: Place) -> PaletteRowIcon {
        switch place {
        case .type(let id): .type(icon: model.typeNames.entry(id)?.icon, family: model.typeNames.family(id))
        case .view: .symbol(.view)
        case .tag: .symbol(.tag)
        case .collection: .symbol(.collection)
        case .yourMarfa: .symbol(.gear)
        default: .symbol(.command)
        }
    }

    // MARK: The capsule

    @ViewBuilder private func bar(for chosen: PaletteEntry) -> some View {
        PaletteBar {
            if chosen.itemID != nil {
                PaletteBarButton(Text(DesignWords.open), shortcut: ShortcutKeys("\r")) { model.run(chosen) }
                if palette.mode == .items {
                    PaletteBarButton(
                        Text(DesignWords.actions), shortcut: ShortcutKeys("j", .command), isOn: palette.actionsShown,
                        action: toggleActions)
                }
            } else {
                PaletteBarButton(Text(DesignWords.run), shortcut: ShortcutKeys("\r")) { model.run(chosen) }
            }
        }
    }

    // MARK: Actions

    @ViewBuilder private var actionsPanel: some View {
        if let item = model.actionsItem {
            let groups = model.actions(for: item)
            let ids = groups.flatMap { $0 }.map(\.rawValue)
            let chosen = palette.chosenAction(in: ids)
            ActionsPanel(
                item: .init(
                    icon: model.typeNames.entry(item.type)?.icon, family: model.typeNames.family(item.type),
                    title: Text(verbatim: RowText.name(item)))
            ) {
                if groups.isEmpty {
                    PaletteQuietLine(Text(DesignWords.noResults))
                } else {
                    ForEach(groups.indices, id: \.self) { index in
                        if index > 0 { ActionsSeparator() }
                        ForEach(groups[index], id: \.self) { action in
                            ActionsRow(
                                model.actionDesign(action, for: item), shortcut: model.actionKeys(action),
                                isChosen: action.rawValue == chosen
                            ) { model.perform(action, on: item) }
                            .onContinuousHover { phase in
                                if case .active = phase { palette.chooseAction(action.rawValue) }
                            }
                        }
                    }
                }
            } field: {
                PaletteTextField(
                    text: Binding(get: { palette.actionsText }, set: { palette.typeAction($0) }),
                    prompt: .searchActionsPrompt, in: .actions
                )
                .focused($focus, equals: .actions)
                .onSubmit {
                    if let chosen, let action = PaletteAction(rawValue: chosen) { model.perform(action, on: item) }
                }
            }
            .actionsMotion(isShown: palette.actionsShown)
        }
    }

    /// ⌘J or the Actions button: opens or closes Actions, and moves the keyboard in the same change, so a key pressed
    /// straight after reaches the panel's field.
    private func toggleActions() {
        palette.toggleActions(isAvailable: model.actionsItem != nil)
        focus = palette.actionsShown ? .actions : .field
    }

    private func move(_ delta: Int, _ entries: [PaletteEntry]) -> KeyPress.Result {
        if palette.actionsShown, let item = model.actionsItem {
            palette.moveAction(by: delta, in: model.actions(for: item).flatMap { $0 }.map(\.rawValue))
        } else {
            palette.move(by: delta, in: entries)
        }
        return .handled
    }

    /// Tells VoiceOver how many results the words found, when a search answers.
    private func announceCount() {
        guard let count = palette.count else { return }
        AccessibilityNotification.Announcement(String(localized: DesignWords.resultCount(count))).post()
    }
}
