import BrowserCore
import BrowserDesign
import SwiftUI

import enum Marfa.Tier

/// Quick Add, drawn from its model: the part ``QuickAdd`` with Quick Add's words and keys.
///
/// It needs no browser window, so a panel of its own can hold it.
struct QuickAddView: View {
    @Bindable private var model: QuickAddModel
    // periphery:ignore - Used only through its binding, which Periphery does not follow.
    @State private var selection: TextSelection?
    @FocusState private var focus: QuickAddFocus?

    init(model: QuickAddModel) {
        self.model = model
    }

    var body: some View {
        QuickAdd(
            typeIcon: model.icon(of: model.type), typeLabel: Text(verbatim: model.label(of: model.type)),
            typeMenu: { typeMenu }, tierMenu: { tierMenu }, words: words, title: $model.title,
            titleSelection: $selection, chips: chips, chosenChip: chosenChip, token: token,
            endText: $model.endText, focus: $focus, keyboard: Self.keyboard(for: model.cursor), rows: rows,
            matches: matches, chosenMatch: model.chosenMatch,
            failure: model.failure.map { Text(verbatim: $0) }, canAdd: model.canAdd,
            addHelp: model.problem.map { Text(verbatim: Words.newItemProblem($0)) }, isBusy: model.isAdding,
            onChooseChip: { model.place(.chip($0)) }, onChooseMatch: { model.choose(match: $0) },
            onKey: { key, caretAtEnd in model.press(key, caretAtEnd: caretAtEnd) }
        )
        .onAppear { model.appear() }
        .onDisappear { model.disappear() }
        .onChange(of: focus) { _, focus in
            // A click into a field moves the cursor there. A chosen chip keeps the keyboard in the field at the end.
            switch focus {
            case .title:
                model.place(stop: .line)
                if model.cursor != .title { model.place(.title) }
            case .end:
                model.place(stop: .line)
                if model.cursor == .title { model.place(.end) }
            case .chips: model.place(stop: .line)
            case .type: model.place(stop: .type)
            case .tier: model.place(stop: .tier)
            case .addText: model.place(stop: .addText)
            case .add: model.place(stop: .add)
            case .addAndOpen: model.place(stop: .addAndOpen)
            case nil: break
            }
        }
        .onChange(of: model.stop) { _, stop in
            focus = Self.focus(of: stop, cursor: model.cursor)
        }
        .onChange(of: model.canAdd) { _, canAdd in
            // Add and Add and Open are dimmed and cannot hold the keyboard, so it goes back to the line.
            if !canAdd, model.stop == .add || model.stop == .addAndOpen { model.place(stop: .line) }
        }
    }

    private static func focus(of stop: QuickAddModel.Stop, cursor: QuickAddModel.Cursor) -> QuickAddFocus {
        switch stop {
        case .line: keyboard(for: cursor)
        case .type: .type
        case .tier: .tier
        case .addText: .addText
        case .add: .add
        case .addAndOpen: .addAndOpen
        }
    }

    private static func keyboard(for cursor: QuickAddModel.Cursor) -> QuickAddFocus {
        switch cursor {
        case .title: .title
        case .chip: .chips
        case .end: .end
        }
    }

    private var words: QuickAddWords {
        .init(
            placeholder: Text(verbatim: Words.quickAddPlaceholder(model.label(of: model.type))),
            inWord: Text(verbatim: Words.quickAddIn.string),
            tier: Text(verbatim: model.tier == .feed ? Words.feed.string : Words.library.string),
            tierSymbol: model.tier == .feed ? .feed : .library, tierHelp: Text(verbatim: Words.quickAddTierTip.string),
            addText: model.offersAddText ? Text(verbatim: Words.quickAddAddText.string) : nil,
            add: Text(verbatim: Words.quickAddAdd.string), addAndOpen: Text(verbatim: Words.quickAddAddAndOpen.string))
    }

    @ViewBuilder private var typeMenu: some View {
        ForEach(model.allTypes) { entry in
            Button(entry.label) { model.choose(type: entry.id) }
        }
    }

    @ViewBuilder private var tierMenu: some View {
        Button(Words.library.string) { model.setTier(.library) }
        Button(Words.feed.string) { model.setTier(.feed) }
    }

    private var chips: [QuickAddChip] {
        model.chips.map { .init(id: $0.id, label: Text(verbatim: $0.label), value: $0.value) }
    }

    private var chosenChip: Int? {
        if case .chip(let index) = model.cursor { index } else { nil }
    }

    private var token: Text? {
        guard let token = model.token else { return nil }
        return Text(verbatim: token.field?.label ?? String(token.prefix.rawValue))
    }

    private var rows: [QuickAddKeyRow] {
        let matching = model.token?.prefix
        var rows: [QuickAddKeyRow] = [
            .init(
                id: "type", key: model.tabMovesFocus() ? "" : "⇥", label: Text(verbatim: Words.quickAddType.string),
                offers: model.typeOffers.map { entry in
                    .init(
                        id: entry.id, title: entry.label, icon: model.icon(of: entry.id), isOn: entry.id == model.type,
                        action: { model.choose(type: entry.id) })
                }),
            .init(
                id: "tag", key: "#", label: Text(verbatim: Words.quickAddTag.string),
                offers: model.tagOffers.map { name in .init(id: name, title: name, action: { model.choose(tag: name) })
                },
                showsMatches: matching == .tag),
            .init(
                id: "link", key: "@", label: Text(verbatim: Words.quickAddParent.string),
                offers: model.linkOffers.map { offer in
                    .init(
                        id: offer.id, title: offer.title, icon: model.icon(of: offer.type),
                        action: { model.choose(offer: offer) })
                }, showsMatches: matching == .link),
        ]
        if !model.propertyOffers.isEmpty || matching == .property {
            rows.append(
                .init(
                    id: "property", key: "/", label: Text(verbatim: Words.quickAddProperty.string),
                    offers: model.propertyOffers.map { field in
                        .init(id: field.name, title: field.label, action: { model.choose(field: field) })
                    }, showsMatches: matching == .property))
        }
        return rows
    }

    private var matches: [QuickAddMatch] {
        model.matches.map { match in
            switch match.kind {
            case .item(_, let type):
                .init(id: match.id, title: match.title, detail: match.detail, icon: model.icon(of: type))
            default: .init(id: match.id, title: match.title, detail: match.detail)
            }
        }
    }
}

extension View {
    /// Shows the window's Quick Add over its page while `host.quickAdd` is set.
    ///
    /// Its top is ``PartSize/paletteTop`` down the window, and it is as wide as ``PartSize/quickAdd`` or the window less
    /// ``PartSize/paletteMargin`` at each side, with no veil.
    /// It fades in, fades out on Esc and goes at once after Add, and a click outside closes it only while nothing is typed.
    func quickAdd(host: QuickAddHost) -> some View {
        modifier(QuickAddOverlay(host: host))
    }
}

private struct QuickAddOverlay: ViewModifier {
    let host: QuickAddHost
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.interfaceTextSize) private var textSize

    func body(content: Content) -> some View {
        content.overlay {
            if let quickAdd = host.quickAdd {
                // Placed from the window's own top, not below the title bar's safe area, in either bar, as the palette is.
                GeometryReader { window in
                    ZStack(alignment: .top) {
                        Color.clear
                            .contentShape(.rect)
                            .onTapGesture { quickAdd.clickedOutside() }
                        QuickAddView(model: quickAdd)
                            .frame(
                                width: min(
                                    TextScale.points(PartSize.quickAdd, textSize: textSize),
                                    window.size.width - PartSize.paletteMargin * 2)
                            )
                            .padding(.top, window.size.height * PartSize.paletteTop)
                    }
                }
                .ignoresSafeArea()
                .transition(.opacity)
            }
        }
        .animation(
            host.quickAdd != nil || host.fadesOut ? Motion.fade(reduceMotion: reduceMotion) : nil,
            value: host.quickAdd == nil)
    }
}
