import AppKit
import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI

extension View {
    /// Shows the window's palette over this view while it is open.
    ///
    /// The page behind stays at full strength, with no veil; a click outside the palette closes it.
    func palette(model: ShellModel) -> some View {
        modifier(PaletteOverlay(model: model))
    }
}

private struct PaletteOverlay: ViewModifier {
    let model: ShellModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let palette = model.paletteHost.palette
        content
            .overlay {
                if palette.isShown {
                    // Placed from the window's own top, not below the title bar's safe area, in either bar.
                    GeometryReader { proxy in
                        PaletteLayer(model: model, room: proxy.size)
                    }
                    .ignoresSafeArea()
                    .transition(.opacity)
                }
            }
            .animation(palette.changeFades ? Motion.fade(reduceMotion: reduceMotion) : nil, value: palette.isShown)
    }
}

/// The palette placed in the window: ``PartSize/paletteTop`` down from the window's top, ``PartSize/palette`` wide or the
/// window less ``PartSize/paletteMargin`` at each side, its list no taller than leaves that margin under it.
private struct PaletteLayer: View {
    let model: ShellModel
    let room: CGSize
    @Environment(\.interfaceTextSize) private var textSize

    var body: some View {
        let top = (room.height * PartSize.paletteTop).rounded()
        let width = max(
            0, min(TextScale.points(PartSize.palette, textSize: textSize), room.width - 2 * PartSize.paletteMargin))
        let field = TextScale.points(PartSize.paletteField, textSize: textSize)
        let listHeight = max(0, room.height - top - field - Spacing.hairline - PartSize.paletteMargin)
        ZStack(alignment: .top) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { model.paletteHost.palette.hide(fading: true) }
                .accessibilityHidden(true)
            PaletteView(host: model.paletteHost, commands: model, listHeight: listHeight)
                .frame(width: width)
                .padding(.top, top)
        }
    }
}

/// The palette's content: its field, its list, its capsule and the Actions panel, with every key it answers.
///
/// The keyboard is in the palette's field, or in Actions' field while Actions shows, from the update that shows it.
///
/// A browser window passes its model as `commands`, which draws the commands mode's rows. The panel over another app
/// passes none, and its palette never leaves the items mode.
struct PaletteView: View {
    let host: PaletteHost
    let commands: ShellModel?
    let listHeight: CGFloat

    private var palette: PaletteModel { host.palette }

    var body: some View {
        let sections = host.sections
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
        .onKeyPress(.upArrow) { move(-1, entries) }
        .onKeyPress(.downArrow) { move(1, entries) }
        .onKeyPress(keys: ["p", "n"]) { press in
            guard press.modifiers == .control else { return .ignored }
            return move(press.key == "p" ? -1 : 1, entries)
        }
        .onKeyPress(keys: ["j"]) { press in
            guard press.modifiers == .command else { return .ignored }
            host.toggleActions()
            return .handled
        }
        .onKeyPress(.return, phases: .down) { press in
            guard press.modifiers == .command else { return .ignored }
            host.openChosenInNewWindow()
            return .handled
        }
        .onExitCommand { palette.escape() }
        .onChange(of: palette.foundWords) { announceCount() }
    }

    // MARK: The field

    private var fieldRow: some View {
        PaletteFieldRow(
            finding: palette.mode == .items ? .items : .commands, count: palette.count,
            countIsAtLeast: palette.countIsAtLeast, isSearching: palette.isSearching,
            switchMode: { host.switchMode() },
            field: {
                PaletteTextField(
                    text: Binding(get: { palette.text }, set: { palette.type($0) }),
                    prompt: palette.mode == .items ? .searchItemsPrompt : .searchCommandsPrompt,
                    hasKeyboard: !palette.actionsShown
                )
                .onSubmit { host.runChosen() }
            })
    }

    // MARK: The list

    @ViewBuilder
    private func list(_ sections: [PaletteSection], entries: [PaletteEntry], chosen: PaletteEntry?) -> some View {
        if palette.mode == .items, palette.showsNothingFound {
            PaletteNothingFound(
                offer: Text(DesignWords.newItemNamed(type: host.newTypeName, title: palette.words)),
                canMake: palette.foundNothing, make: { host.runChosen() })
        } else if entries.isEmpty, palette.searchFailed {
            PaletteQuietLine(Text(verbatim: Words.searchFailed.string))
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
                icon: host.marfa.catalog.typeNames.entry(found.row.type)?.icon,
                family: host.marfa.catalog.typeNames.family(found.row.type),
                title: PaletteResults.marked(RowText.name(found.row), words), line: line(of: found, words: words),
                feed: found.row.tier == .feed ? Text(DesignWords.feed) : nil,
                when: Text(verbatim: ShellDates.when(found.row.updated)), kind: typeKind(found.row.type),
                isChosen: isChosen, action: { host.run(entry) })
        case .namedItem(let row):
            PaletteCommandRow(
                icon: .type(
                    icon: host.marfa.catalog.typeNames.entry(row.type)?.icon,
                    family: host.marfa.catalog.typeNames.family(row.type)),
                title: Text(verbatim: RowText.name(row)), kind: typeKind(row.type), isChosen: isChosen,
                action: { host.run(entry) })
        case .command(let command):
            PaletteCommandRow(
                icon: .symbol(PaletteCommands.symbol(of: command)),
                title: Text(verbatim: commands?.title(of: command) ?? command.title),
                shortcut: host.marfa.services.shortcut(command)?.keys,
                isDestructive: PaletteCommands.isDestructive(command), isEnabled: commands?.isEnabled(command) ?? false,
                kind: Text(verbatim: Words.kindCommand.string), isChosen: isChosen, action: { host.run(entry) })
        case .place(let place, let title):
            PaletteCommandRow(
                icon: icon(of: place), title: Text(verbatim: title), kind: Text(verbatim: Self.kind(of: place).string),
                isChosen: isChosen, action: { host.run(entry) })
        case .favourite(_, let isOn):
            PaletteCommandRow(
                icon: .symbol(.star), title: Text(isOn ? DesignWords.removeFromFavorites : .addToFavorites),
                kind: Text(verbatim: Words.kindCommand.string), isChosen: isChosen, action: { host.run(entry) })
        }
    }

    /// An item's type, as VoiceOver says it after the item's name.
    private func typeKind(_ type: String) -> Text? {
        host.marfa.catalog.typeNames.entry(type).map { Text(verbatim: $0.label) }
    }

    /// What a place is, as VoiceOver says it after the place's name.
    static func kind(of place: Place) -> Words {
        switch place {
        case .type: .kindType
        case .view: .kindView
        case .tag: .kindTag
        default: .kindPage
        }
    }

    /// The line under a result: the words round what was found when they say more than the title, or else the start
    /// of the item's text.
    private func line(of found: FoundItem, words: [String]) -> [MarkedRun]? {
        if let excerpt = found.excerpt, host.marfa.services.preferences.showsMatchingLine,
            PaletteResults.excerpt(excerpt, saysMoreThan: found.row.title)
        {
            return PaletteResults.runs(of: excerpt)
        }
        return found.row.preview.map { PaletteResults.marked($0, words) }
    }

    private func icon(of place: Place) -> PaletteRowIcon {
        switch place {
        case .type(let id):
            .type(icon: host.marfa.catalog.typeNames.entry(id)?.icon, family: host.marfa.catalog.typeNames.family(id))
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
                PaletteBarButton(Text(DesignWords.open), shortcut: ShortcutKeys("\r")) { host.run(chosen) }
                if palette.mode == .items {
                    PaletteBarButton(
                        Text(DesignWords.actions), shortcut: ShortcutKeys("j", .command), isOn: palette.actionsShown,
                        action: host.toggleActions)
                }
            } else {
                PaletteBarButton(Text(DesignWords.run), shortcut: ShortcutKeys("\r")) { host.run(chosen) }
            }
        }
    }

    // MARK: Actions

    @ViewBuilder private var actionsPanel: some View {
        if let item = host.actionsItem {
            let groups = host.actions(for: item)
            let ids = groups.flatMap { $0 }.map(\.rawValue)
            let chosen = palette.chosenAction(in: ids)
            ActionsPanel(
                item: .init(
                    icon: host.marfa.catalog.typeNames.entry(item.type)?.icon,
                    family: host.marfa.catalog.typeNames.family(item.type),
                    title: Text(verbatim: RowText.name(item)))
            ) {
                if groups.isEmpty {
                    PaletteQuietLine(Text(DesignWords.noResults))
                } else {
                    ForEach(groups.indices, id: \.self) { index in
                        if index > 0 { ActionsSeparator() }
                        ForEach(groups[index], id: \.self) { action in
                            ActionsRow(
                                host.actionDesign(action, for: item), shortcut: host.actionKeys(action),
                                isChosen: action.rawValue == chosen
                            ) { host.perform(action, on: item) }
                            .onContinuousHover { phase in
                                if case .active = phase { palette.chooseAction(action.rawValue) }
                            }
                        }
                    }
                }
            } field: {
                PaletteTextField(
                    text: Binding(get: { palette.actionsText }, set: { palette.typeAction($0) }),
                    prompt: .searchActionsPrompt, in: .actions, hasKeyboard: palette.actionsShown
                )
                .onSubmit {
                    if let chosen, let action = PaletteAction(rawValue: chosen) { host.perform(action, on: item) }
                }
            }
            .actionsMotion(isShown: palette.actionsShown)
        }
    }

    private func move(_ delta: Int, _ entries: [PaletteEntry]) -> KeyPress.Result {
        if palette.actionsShown, let item = host.actionsItem {
            palette.moveAction(by: delta, in: host.actions(for: item).flatMap { $0 }.map(\.rawValue))
        } else {
            palette.move(by: delta, in: entries)
        }
        return .handled
    }

    /// Tells VoiceOver how many results the words found, when a search answers.
    private func announceCount() {
        guard let count = palette.count else { return }
        let words =
            palette.countIsAtLeast ? DesignWords.resultCountAtLeastSpoken(count) : DesignWords.resultCount(count)
        AccessibilityNotification.Announcement(String(localized: words)).post()
    }
}
