import SwiftUI

/// What the palette finds: items, or the app's commands.
public enum PaletteFinding: Sendable, Hashable {
    case items
    case commands
}

/// The palette: one window over the app that finds items or commands as a person types.
///
/// Its field row leads with the mode button (``PaletteLens``) and ends with the count; under a hairline, the list
/// holds the results in groups. The capsule at the foot (``PaletteBar``) says what Return does and opens Actions,
/// and the Actions panel (``ActionsPanel``) rises from its trailing button.
///
/// It draws its own ground, shadow and corners, so it needs no window of the app behind it: on a floating surface with
/// the command shadow and corners of 20, solid in Classic and Liquid Glass in Glass. It is as wide as it is given, up
/// to ``PartSize/palette``; whoever shows it gives it the window's width less ``PartSize/paletteMargin`` at each side.
/// Its height follows what its list holds, up to `listHeight`, and changes at once: nothing in it is animated.
public struct Palette<Field: View, Content: View, Foot: View, Panel: View>: View {
    private let listHeight: CGFloat
    private let showsFoot: Bool
    private let field: Field
    private let content: Content
    private let foot: Foot
    private let panel: Panel

    /// Creates the palette.
    ///
    /// - Parameters:
    ///   - listHeight: The most the list is tall, which is at most ``PartSize/paletteList``.
    ///   - showsFoot: Whether the capsule shows, so the list keeps room for it at its end.
    ///   - field: The field row, a ``PaletteFieldRow``.
    ///   - content: The list's rows, headings and messages. The palette scrolls them.
    ///   - foot: The capsule at the foot, a ``PaletteBar``, or nothing while no row is chosen.
    ///   - panel: The Actions panel, which sits with its foot ``PartSize/actionsGap`` above the capsule.
    public init(
        listHeight: CGFloat = PartSize.paletteList, showsFoot: Bool, @ViewBuilder field: () -> Field,
        @ViewBuilder content: () -> Content, @ViewBuilder foot: () -> Foot, @ViewBuilder panel: () -> Panel
    ) {
        self.listHeight = min(listHeight, PartSize.paletteList)
        self.showsFoot = showsFoot
        self.field = field()
        self.content = content()
        self.foot = foot()
        self.panel = panel()
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.command)
        VStack(spacing: 0) {
            field
            Rectangle().fill(DesignColor.line).frame(height: Spacing.hairline)
            PaletteScroll(maxHeight: listHeight, keepsFootRoom: showsFoot) { content }
        }
        .frame(maxWidth: PartSize.palette)
        .clipShape(shape)
        .overlay(alignment: .bottomTrailing) {
            foot.padding([.trailing, .bottom], PartSize.paletteBarInset)
        }
        .overlay(alignment: .bottomTrailing) {
            panel
                .padding(.trailing, PartSize.paletteBarInset)
                .padding(.bottom, PartSize.paletteBarInset + PartSize.paletteBar + PartSize.actionsGap)
        }
        .floatingSurface(in: shape, shadow: .command)
    }
}

/// The palette's list: as tall as what it holds, up to `maxHeight`, and scrolled past that.
///
/// While the capsule shows, it keeps ``PartSize/paletteBarRoom`` clear at its end, so the capsule never covers the
/// last row.
struct PaletteScroll<Content: View>: View {
    let maxHeight: CGFloat
    let keepsFootRoom: Bool
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(Spacing.step6)
                .padding(.bottom, keepsFootRoom ? PartSize.paletteBarRoom - Spacing.step6 : 0)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: maxHeight)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The palette's field row, 56 high: the mode button, the field, and at its end how many were found.
///
/// While a search goes on for longer than ``LoadingSpinner/delay``, a small spinner takes the count's place.
public struct PaletteFieldRow<Field: View>: View {
    private let finding: PaletteFinding
    private let count: Int?
    private let countIsAtLeast: Bool
    private let isSearching: Bool
    private let switchMode: @MainActor () -> Void
    private let field: Field
    @State private var showsSpinner = false

    /// Creates the row.
    ///
    /// - Parameters:
    ///   - finding: What the palette finds now, which the mode button shows.
    ///   - count: How many results were found for the words typed, or `nil` for no count.
    ///   - countIsAtLeast: Whether more may match than `count`, because the search gave a full page; the count then
    ///     reads “100+”.
    ///   - isSearching: Whether a search for the words typed is under way.
    ///   - switchMode: What a click on the mode button does.
    ///   - field: The text field, a ``PaletteTextField``.
    public init(
        finding: PaletteFinding, count: Int?, countIsAtLeast: Bool = false, isSearching: Bool,
        switchMode: @escaping @MainActor () -> Void, @ViewBuilder field: () -> Field
    ) {
        self.finding = finding
        self.count = count
        self.countIsAtLeast = countIsAtLeast
        self.isSearching = isSearching
        self.switchMode = switchMode
        self.field = field()
    }

    public var body: some View {
        HStack(spacing: Spacing.step8) {
            PaletteLens(finding, action: switchMode)
            field
            if showsSpinner {
                ProgressView().controlSize(.small)
            } else if let count {
                Group {
                    if countIsAtLeast { Text(Words.resultCountAtLeast(count)) } else { Text(count, format: .number) }
                }
                .monospacedDigit()
                .textStyle(.callout)
                .foregroundStyle(DesignColor.textSecondary)
            }
        }
        .padding(.leading, Spacing.step12)
        .padding(.trailing, Spacing.step16)
        .scaledFrame(height: PartSize.paletteField)
        .task(id: isSearching) {
            guard isSearching else {
                showsSpinner = false
                return
            }
            if await LoadingSpinner.waitsOut(LoadingSpinner.delay) { showsSpinner = true }
        }
    }
}

/// The text field of the palette or of its Actions panel: plain, with no ring.
///
/// It has the keyboard while `hasKeyboard` is true, from the update that shows it or turns that on, so a key pressed
/// straight after reaches it.
public struct PaletteTextField: View {
    /// Which field it is, which sets its size.
    public enum Place: Sendable {
        /// The palette's own field, in the field row's size.
        case palette
        /// The Actions panel's field, in the body size.
        case actions
    }

    @Binding private var text: String
    private let prompt: Words
    private let place: Place
    private let hasKeyboard: Bool

    /// Creates the field.
    ///
    /// - Parameters:
    ///   - text: What is typed.
    ///   - prompt: What it says before anything is typed, such as “Search items”.
    ///   - place: Which field it is.
    ///   - hasKeyboard: Whether it has the keyboard.
    public init(text: Binding<String>, prompt: Words, in place: Place = .palette, hasKeyboard: Bool = false) {
        _text = text
        self.prompt = prompt
        self.place = place
        self.hasKeyboard = hasKeyboard
    }

    @Environment(\.interfaceTextSize) private var textSize

    public var body: some View {
        TextField(text: $text, prompt: Text(prompt).foregroundStyle(DesignColor.textTertiary)) { Text(prompt) }
            .textFieldStyle(.plain)
            .font((place == .palette ? TextStyle.field : TextStyle.body).font(textSize: textSize))
            .foregroundStyle(DesignColor.text)
            .frame(maxWidth: .infinity)
            .takesKeyboard(hasKeyboard)
    }
}

/// The palette's mode button, at the start of its field: a magnifier while it finds items, the Command symbol while it
/// finds commands.
///
/// At rest it is the glyph alone; under the pointer a round fill shows behind it, a step darker while it is pressed.
/// Assistive apps name it by what a click does.
public struct PaletteLens: View {
    private let finding: PaletteFinding
    private let action: @MainActor () -> Void

    /// Creates the button.
    ///
    /// - Parameters:
    ///   - finding: What the palette finds now.
    ///   - action: Switches to the other mode.
    public init(_ finding: PaletteFinding, action: @escaping @MainActor () -> Void) {
        self.finding = finding
        self.action = action
    }

    public var body: some View {
        let name: Words = finding == .items ? .searchCommands : .searchItems
        Button(action: action) {
            SymbolIcon(
                finding == .items ? .search : .command,
                size: finding == .items ? PartSize.paletteLensGlyph : PartSize.paletteLensCommand)
        }
        .buttonStyle(PaletteLensStyle())
        .help(Text(name))
        .accessibilityLabel(Text(name))
    }
}

private struct PaletteLensStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(DesignColor.textSecondary)
            .frame(width: PartSize.paletteLens, height: PartSize.paletteLens)
            .background(fill(isPressed: configuration.isPressed), in: Circle())
            .contentShape(Circle())
            .onHover { isHovered = $0 }
    }

    private func fill(isPressed: Bool) -> AnyShapeStyle {
        if isPressed { return AnyShapeStyle(DesignColor.controlFillStrong) }
        return isHovered ? AnyShapeStyle(DesignColor.controlFill) : AnyShapeStyle(.clear)
    }
}

/// A group heading in the palette's list, such as Titles or Recently Opened: 26 high, in the quiet gray.
public struct PaletteHeading: View {
    private let title: Text
    private let isFirst: Bool

    /// Creates the heading.
    ///
    /// - Parameters:
    ///   - title: The group's name.
    ///   - isFirst: Whether it heads the list, which then has no space above it.
    public init(_ title: Text, isFirst: Bool) {
        self.title = title
        self.isFirst = isFirst
    }

    public var body: some View {
        title
            .textStyle(.subheadline)
            .lineLimit(1)
            .foregroundStyle(DesignColor.textSecondary)
            .padding(.horizontal, Spacing.textEdge)
            .frame(maxWidth: .infinity, alignment: .leading)
            .scaledFrame(minHeight: PartSize.paletteHeading, alignment: .leading)
            .padding(.top, isFirst ? 0 : Spacing.step6)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A stretch of text, marked where a search matched it.
public struct MarkedRun: Hashable, Sendable {
    public var text: String
    public var isMatch: Bool

    public init(_ text: String, isMatch: Bool) {
        self.text = text
        self.isMatch = isMatch
    }

    /// The runs as one text, each match on the highlight colour.
    static func styled(_ runs: [MarkedRun]) -> AttributedString {
        runs.reduce(into: AttributedString()) { styled, run in
            var part = AttributedString(run.text)
            if run.isMatch { part.backgroundColor = DesignColor.highlight }
            styled += part
        }
    }
}

/// One result in the palette, 48 high: the type's icon, the name, and one line under it, then Feed for an item in the
/// feed, then when.
///
/// The name and its line are each cut with an ellipsis, and the words that matched are on the highlight colour. A
/// result with no line shows its name alone, in the middle of its row. The chosen row takes the current fill.
public struct PaletteItemRow: View {
    private let icon: String?
    private let family: TypeFamily
    private let title: [MarkedRun]
    private let line: [MarkedRun]?
    private let feed: Text?
    private let when: Text
    private let isChosen: Bool
    private let action: @MainActor () -> Void

    /// Creates the row.
    ///
    /// - Parameters:
    ///   - icon: The type's icon ID as Marfa gives it.
    ///   - family: The type's family.
    ///   - title: The item's name, marked where it matched.
    ///   - line: The words around what was found, or the start of the item's text; `nil` for none.
    ///   - feed: Feed's name for an item in the feed, or `nil` for an item in the library.
    ///   - when: When the item last changed, as a list writes it.
    ///   - isChosen: Whether the row is the chosen one, which Return opens.
    ///   - action: Opens the item.
    public init(
        icon: String?, family: TypeFamily, title: [MarkedRun], line: [MarkedRun]?, feed: Text?, when: Text,
        isChosen: Bool, action: @escaping @MainActor () -> Void
    ) {
        self.icon = icon
        self.family = family
        self.title = title
        self.line = line
        self.feed = feed
        self.when = when
        self.isChosen = isChosen
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.related) {
                TypeIcon(icon, family: family)
                VStack(alignment: .leading, spacing: Spacing.hairline) {
                    Text(MarkedRun.styled(title))
                        .textStyle(.body)
                        .foregroundStyle(DesignColor.text)
                        .lineLimit(1)
                    if let line, !line.isEmpty {
                        Text(MarkedRun.styled(line))
                            .textStyle(.callout)
                            .foregroundStyle(DesignColor.textSecondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let feed { TierLabel(feed, style: .feed) }
                when
                    .textStyle(.callout)
                    .monospacedDigit()
                    .foregroundStyle(DesignColor.textSecondary)
                    .lineLimit(1)
                    .fixedSize()
                    .scaledFrame(minWidth: ColumnWidth.time, alignment: .trailing)
            }
            .padding(.horizontal, Spacing.textEdge)
            .scaledFrame(height: PartSize.paletteItemRow)
            .rowFill(isChosen ? .current : .none, isHovered: false, radius: Radius.row)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// What leads a command row: a symbol in the quiet gray, or an item's type icon.
public enum PaletteRowIcon: Sendable, Hashable {
    case symbol(Symbol)
    case type(icon: String?, family: TypeFamily)
}

/// A command in the palette, 36 high: its icon, its name and its shortcut, or an item named by its title alone.
///
/// A command in the destructive role, such as Move to Bin, is drawn in the destructive colour. A command that cannot
/// run now is dimmed. The chosen row takes the current fill.
public struct PaletteCommandRow: View {
    private let icon: PaletteRowIcon
    private let title: Text
    private let shortcut: ShortcutKeys?
    private let isDestructive: Bool
    private let isEnabled: Bool
    private let isChosen: Bool
    private let action: @MainActor () -> Void

    /// Creates the row.
    ///
    /// - Parameters:
    ///   - icon: The command's symbol, or the item's type icon.
    ///   - title: The command's name, or the item's.
    ///   - shortcut: The command's shortcut now, or `nil` for none.
    ///   - isDestructive: Whether the command takes the destructive role.
    ///   - isEnabled: Whether the command can run now.
    ///   - isChosen: Whether the row is the chosen one, which Return runs.
    ///   - action: Runs the command, or opens the item.
    public init(
        icon: PaletteRowIcon, title: Text, shortcut: ShortcutKeys? = nil, isDestructive: Bool = false,
        isEnabled: Bool = true, isChosen: Bool, action: @escaping @MainActor () -> Void
    ) {
        self.icon = icon
        self.title = title
        self.shortcut = shortcut
        self.isDestructive = isDestructive
        self.isEnabled = isEnabled
        self.isChosen = isChosen
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.related) {
                lead
                title
                    .textStyle(.body)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(isDestructive ? DesignColor.destructive : DesignColor.text)
                if let shortcut { ShortcutText(shortcut) }
            }
            .padding(.horizontal, Spacing.textEdge)
            .scaledFrame(height: PartSize.paletteCommandRow)
            .opacity(isEnabled ? 1 : ControlFade.iconButton)
            .rowFill(isChosen ? .current : .none, isHovered: false, radius: Radius.row)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    @ViewBuilder private var lead: some View {
        switch icon {
        case .symbol(let symbol):
            SymbolIcon(symbol, size: IconSize.button, box: PartSize.icon)
                .foregroundStyle(isDestructive ? DesignColor.destructive : DesignColor.textSecondary)
        case .type(let icon, let family):
            TypeIcon(icon, family: family)
        }
    }
}

/// One quiet line in a list that found nothing, such as "No Results", so the list is never a field alone.
public struct PaletteQuietLine: View {
    private let text: Text

    public init(_ text: Text) {
        self.text = text
    }

    public var body: some View {
        text
            .textStyle(.body)
            .foregroundStyle(DesignColor.textSecondary)
            .frame(maxWidth: .infinity).scaledFrame(minHeight: RowHeight.list)
    }
}

/// A problem over the palette's list, such as why an item could not be made from the words typed: a warning mark and
/// the words, which wrap, so the list never hides them.
public struct PaletteProblemLine: View {
    private let text: Text

    public init(_ text: Text) {
        self.text = text
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.step8) {
            SymbolIcon(.warning, size: IconSize.glyph).foregroundStyle(DesignColor.destructive)
            text
                .textStyle(.body)
                .foregroundStyle(DesignColor.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Spacing.textEdge)
        .frame(maxWidth: .infinity, alignment: .leading).scaledFrame(minHeight: RowHeight.list)
    }
}

/// What the palette shows when nothing is found for the words typed: "No Results", and the button that makes a new
/// item from the words, which Return presses.
public struct PaletteNothingFound: View {
    private let offer: Text?
    private let canMake: Bool
    private let make: @MainActor () -> Void

    /// Creates the message.
    ///
    /// - Parameters:
    ///   - offer: The button's words, such as “New Note “azulejo workshop booking””, or `nil` for no button.
    ///   - canMake: Whether the button works now; it is dimmed while a search for new words is under way.
    ///   - make: Makes the item.
    public init(offer: Text?, canMake: Bool = true, make: @escaping @MainActor () -> Void) {
        self.offer = offer
        self.canMake = canMake
        self.make = make
    }

    public var body: some View {
        VStack(spacing: Spacing.step12) {
            Text(Words.noResults)
                .textStyle(.title3)
                .foregroundStyle(DesignColor.textTertiary)
            if let offer {
                PaletteBarButton(offer, shortcut: ShortcutKeys("\r"), action: make)
                    .disabled(!canMake)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity).scaledFrame(minHeight: PartSize.paletteEmpty - 2 * Spacing.step6)
    }
}

/// The capsule at the palette's foot: Open (or Run) and Actions, each with its keys.
///
/// It is always solid, with the bar's shadow, so it is never glass on glass.
public struct PaletteBar<Buttons: View>: View {
    private let buttons: Buttons

    public init(@ViewBuilder buttons: () -> Buttons) {
        self.buttons = buttons()
    }

    public var body: some View {
        HStack(spacing: Spacing.tight) { buttons }
            .padding(Spacing.tight)
            .scaledFrame(height: PartSize.paletteBar)
            .surface(DesignColor.raised, in: Capsule(), shadow: .bar)
    }
}

/// A button in the palette's capsule, or alone: its words, then its keys.
///
/// It takes the hover fill under the pointer and the current fill while it is on, such as Actions while its panel is
/// open.
public struct PaletteBarButton: View {
    private let title: Text
    private let shortcut: ShortcutKeys
    private let isOn: Bool
    private let action: @MainActor () -> Void

    /// Creates the button.
    ///
    /// - Parameters:
    ///   - title: The button's words.
    ///   - shortcut: The keys that do the same.
    ///   - isOn: Whether it is pressed in, as Actions is while its panel is open.
    ///   - action: What it does.
    public init(
        _ title: Text, shortcut: ShortcutKeys, isOn: Bool = false, action: @escaping @MainActor () -> Void
    ) {
        self.title = title
        self.shortcut = shortcut
        self.isOn = isOn
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.step8) {
                title.textStyle(.body).foregroundStyle(DesignColor.text).lineLimit(1)
                ShortcutText(shortcut)
            }
        }
        .buttonStyle(PaletteBarButtonStyle(isOn: isOn))
    }
}

private struct PaletteBarButtonStyle: ButtonStyle {
    let isOn: Bool
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(isEnabled ? 1 : ControlFade.iconButton)
            .padding(.horizontal, Spacing.related)
            .scaledFrame(height: PartSize.paletteBarButton)
            .background(fill(isPressed: configuration.isPressed), in: Capsule())
            .contentShape(Capsule())
            .fixedSize()
            .onHover { isHovered = $0 }
    }

    private func fill(isPressed: Bool) -> AnyShapeStyle {
        if isOn || isPressed { return AnyShapeStyle(DesignColor.current) }
        return isHovered ? AnyShapeStyle(DesignColor.hover) : AnyShapeStyle(.clear)
    }
}

#if DEBUG
struct PaletteGallery: View {
    private static let tram: [(String?, TypeFamily, [MarkedRun], [MarkedRun]?, Bool, String)] = [
        (
            "lucide:bookmark", .clay, [.init("Tram", isMatch: true), .init(" 28: the full route", isMatch: false)],
            [.init("The 28 runs from Martim Moniz to Campo de Ourique, climbing through Graça", isMatch: false)], true,
            "Yesterday"
        ),
        (
            "lucide:image", .sky, [.init("tram", isMatch: true), .init("-28.jpg", isMatch: false)],
            [.init("In the picture: 28 Prazeres", isMatch: false)], false, "Yesterday"
        ),
        (
            "lucide:square-check", .leaf, [.init("Buy ", isMatch: false), .init("tram", isMatch: true)], nil, false,
            "28 Nov"
        ),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step32) {
            items
            commands
            nothingFound
            HStack(spacing: Spacing.step24) {
                PaletteLens(.items, action: nothing)
                PaletteLens(.commands, action: nothing)
            }
        }
        .padding(Spacing.step24)
        .frame(width: 800)
        .background(DesignColor.desk)
    }

    private var items: some View {
        Palette(showsFoot: true) {
            PaletteFieldRow(finding: .items, count: 9, isSearching: false, switchMode: nothing) {
                PaletteTextField(text: .constant("tram"), prompt: .searchItemsPrompt)
            }
        } content: {
            PaletteHeading(Text(Words.titles), isFirst: true)
            ForEach(Self.tram.indices, id: \.self) { index in
                let row = Self.tram[index]
                PaletteItemRow(
                    icon: row.0, family: row.1, title: row.2, line: row.3, feed: row.4 ? Text(Words.feed) : nil,
                    when: Text(verbatim: row.5), isChosen: index == 0, action: nothing)
            }
            PaletteHeading(Text(Words.inTheText), isFirst: false)
            PaletteItemRow(
                icon: "lucide:sticky-note", family: .gold,
                title: [.init("Lisbon in May: what we decided", isMatch: false)],
                line: [.init("five minutes from the stop on ", isMatch: false), .init("Tram", isMatch: true)],
                feed: nil, when: Text(verbatim: "09:14"), isChosen: false, action: nothing)
        } foot: {
            PaletteBar {
                PaletteBarButton(Text(Words.open), shortcut: ShortcutKeys("\r"), action: nothing)
                PaletteBarButton(
                    Text(Words.actions), shortcut: ShortcutKeys("j", .command), isOn: true, action: nothing)
            }
        } panel: {
            ActionsPanel(
                item: .init(icon: "lucide:bookmark", family: .clay, title: Text(verbatim: "Tram 28: the full route"))
            ) {
                ActionsRow(.open, shortcut: ShortcutKeys("\r"), isChosen: true, action: nothing)
                ActionsRow(.openInNewWindow, shortcut: ShortcutKeys("\r", .command), isChosen: false, action: nothing)
                ActionsRow(
                    .copyLink, shortcut: ShortcutKeys("c", [.option, .shift, .command]), isChosen: false,
                    action: nothing)
                ActionsRow(.addToFavourites, shortcut: ShortcutKeys("d", .command), isChosen: false, action: nothing)
                ActionsSeparator()
                ActionsRow(.moveToBin, shortcut: ShortcutKeys("\u{7F}", .command), isChosen: false, action: nothing)
            } field: {
                PaletteTextField(text: .constant(""), prompt: .searchActionsPrompt, in: .actions)
            }
        }
    }

    private var commands: some View {
        Palette(showsFoot: true) {
            PaletteFieldRow(finding: .commands, count: nil, isSearching: false, switchMode: nothing) {
                PaletteTextField(text: .constant(""), prompt: .searchCommandsPrompt)
            }
        } content: {
            PaletteHeading(Text(verbatim: "Lisbon in May: what we decided"), isFirst: true)
            PaletteCommandRow(
                icon: .symbol(.star), title: Text(Words.removeFromFavourites), shortcut: ShortcutKeys("d", .command),
                isChosen: true, action: nothing)
            PaletteCommandRow(
                icon: .symbol(.link), title: Text(Words.copyLink),
                shortcut: ShortcutKeys("c", [.option, .shift, .command]), isChosen: false, action: nothing)
            PaletteCommandRow(
                icon: .symbol(.bin), title: Text(Words.moveToBin), shortcut: ShortcutKeys("\u{7F}", .command),
                isDestructive: true, isChosen: false, action: nothing)
            PaletteHeading(Text(Words.go), isFirst: false)
            PaletteCommandRow(
                icon: .symbol(.home), title: Text(Words.home), shortcut: ShortcutKeys("1", .command), isChosen: false,
                action: nothing)
            PaletteCommandRow(
                icon: .type(icon: "lucide:table", family: .leaf), title: Text(verbatim: "Household budget 2026"),
                isChosen: false, action: nothing)
        } foot: {
            PaletteBar { PaletteBarButton(Text(Words.run), shortcut: ShortcutKeys("\r"), action: nothing) }
        } panel: {
            EmptyView()
        }
    }

    private var nothingFound: some View {
        Palette(showsFoot: false) {
            PaletteFieldRow(finding: .items, count: 0, isSearching: false, switchMode: nothing) {
                PaletteTextField(text: .constant("azulejo workshop booking"), prompt: .searchItemsPrompt)
            }
        } content: {
            PaletteNothingFound(
                offer: Text(Words.newItemNamed(type: "Note", title: "azulejo workshop booking")), make: nothing)
        } foot: {
            EmptyView()
        } panel: {
            EmptyView()
        }
    }
}

#Preview("Light") {
    PaletteGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    PaletteGallery().preferredColorScheme(.dark)
}

#Preview("Glass") {
    PaletteGallery().environment(\.interfaceStyle, .glass)
}
#endif
