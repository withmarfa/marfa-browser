import SwiftUI

/// A key Quick Add answers itself, before the field it is typed in.
public enum QuickAddKey: Hashable, Sendable {
    case left
    case right
    case delete
    case up
    case down
    case returnKey
    case shiftReturn
    case commandReturn
    case escape
    case tab
    case shiftTab
    /// Switches between the Library and the Feed.
    case optionTab
}

/// Which of Quick Add's places has the keyboard.
public enum QuickAddFocus: Hashable, Sendable {
    /// The title.
    case title
    /// The field after the chips, where a chip is typed.
    case end
    /// A chosen chip: the field after the chips takes the keys, and no caret shows.
    case chips
    /// The type pill, which takes the keyboard where Tab moves focus.
    case type
    /// The pop-up that says where the item lands.
    case tier
    case addText
    case add
    case addAndOpen
}

/// A type's icon, as Marfa names it, in its family's colour.
public struct QuickAddIcon: Hashable, Sendable {
    public var name: String?
    public var family: TypeFamily

    public init(_ name: String?, family: TypeFamily) {
        self.name = name
        self.family = family
    }
}

/// One chip in the line: what it adds, and its value.
public struct QuickAddChip: Identifiable {
    public var id: AnyHashable
    public var label: Text
    public var value: String

    public init(id: AnyHashable, label: Text, value: String) {
        self.id = id
        self.label = label
        self.value = value
    }
}

/// One offer in a key row.
public struct QuickAddOffer: Identifiable {
    public var id: AnyHashable
    public var title: String
    public var icon: QuickAddIcon?
    /// Whether the offer is the one chosen, such as the type made.
    public var isOn: Bool
    public var action: @MainActor () -> Void

    public init(
        id: AnyHashable, title: String, icon: QuickAddIcon? = nil, isOn: Bool = false,
        action: @escaping @MainActor () -> Void
    ) {
        self.id = id
        self.title = title
        self.icon = icon
        self.isOn = isOn
        self.action = action
    }
}

/// One row of what matches the chip being typed.
public struct QuickAddMatch: Identifiable {
    public var id: AnyHashable
    public var title: String
    public var detail: String?
    public var icon: QuickAddIcon?

    public init(id: AnyHashable, title: String, detail: String? = nil, icon: QuickAddIcon? = nil) {
        self.id = id
        self.title = title
        self.detail = detail
        self.icon = icon
    }
}

/// One key and what it offers.
public struct QuickAddKeyRow: Identifiable {
    public var id: AnyHashable
    /// The key as the Mac writes it, such as ⇥ or #.
    public var key: String
    public var label: Text
    public var offers: [QuickAddOffer]
    /// Whether the row shows the matches in place of its offers.
    public var showsMatches: Bool

    public init(id: AnyHashable, key: String, label: Text, offers: [QuickAddOffer], showsMatches: Bool = false) {
        self.id = id
        self.key = key
        self.label = label
        self.offers = offers
        self.showsMatches = showsMatches
    }
}

/// The words of the foot and the line.
public struct QuickAddWords {
    public var placeholder: Text
    public var inWord: Text
    public var tier: Text
    public var tierSymbol: Symbol
    public var tierHelp: Text
    public var addText: Text?
    public var add: Text
    public var addAndOpen: Text

    /// - Parameter addText: Add Text's words, or `nil` where it is not offered.
    public init(
        placeholder: Text, inWord: Text, tier: Text, tierSymbol: Symbol, tierHelp: Text, addText: Text?,
        add: Text, addAndOpen: Text
    ) {
        self.placeholder = placeholder
        self.inWord = inWord
        self.tier = tier
        self.tierSymbol = tierSymbol
        self.tierHelp = tierHelp
        self.addText = addText
        self.add = add
        self.addAndOpen = addAndOpen
    }
}

/// Quick Add: a small window over the app that makes an item from one line.
///
/// The type is a pill in the type's colour at the start, level with the first line however the line wraps. After it,
/// on one left edge: the line (the title, then each chip, then where a chip is typed), and under it one row for each key
/// that adds something, with what the key offers, or what matches while a chip is typed. The match rows keep room for
/// three, so the window changes height once when matching starts and once when it ends. At the foot are where the item
/// lands, Add Text, and Add with Add and Open, which are always there and dimmed until the item can be added.
///
/// It draws its own ground, shadow and corners, solid or Liquid Glass as the `interfaceStyle` environment value
/// says, and is as wide as it is given, up to ``PartSize/quickAdd``, so it needs no window of the app's: a panel of its
/// own can hold it. It grows downwards only when it is placed by its top edge.
public struct QuickAdd<TypeMenu: View, TierMenu: View>: View {
    @Environment(\.interfaceTextSize) private var textSize
    private let typeIcon: QuickAddIcon
    private let typeLabel: Text
    private let typeMenu: TypeMenu
    private let tierMenu: TierMenu
    private let words: QuickAddWords
    private let title: Binding<String>
    private let titleSelection: Binding<TextSelection?>
    private let chips: [QuickAddChip]
    private let chosenChip: Int?
    private let token: Text?
    private let endText: Binding<String>
    private let focus: FocusState<QuickAddFocus?>.Binding
    private let keyboard: QuickAddFocus
    private let rows: [QuickAddKeyRow]
    private let matches: [QuickAddMatch]
    private let chosenMatch: Int
    private let failure: Text?
    private let canAdd: Bool
    private let addHelp: Text?
    private let isBusy: Bool
    private let onChooseChip: @MainActor (Int) -> Void
    private let onChooseMatch: @MainActor (Int) -> Void
    private let onKey: @MainActor (QuickAddKey, Bool) -> Bool

    /// Creates Quick Add.
    ///
    /// - Parameters:
    ///   - typeIcon: The type's icon.
    ///   - typeLabel: The type's name, on the pill.
    ///   - typeMenu: Every type, for the pill's menu.
    ///   - tierMenu: The Library and the Feed, for the foot's pop-up.
    ///   - words: The line's placeholder and the foot's words.
    ///   - title: The title, as typed.
    ///   - titleSelection: The title's selection, which says whether the caret is at its end.
    ///   - chips: The chips, in order.
    ///   - chosenChip: The chip the cursor is on, drawn in the accent tint with an accent edge.
    ///   - token: What starts the chip being typed, such as `#` or a field's name, or `nil` with none being typed.
    ///   - endText: The words of the chip being typed.
    ///   - focus: Which text field has the keyboard, as a click into one says.
    ///   - keyboard: Which place has the keyboard: its field takes it from the first frame it shows.
    ///   - rows: The key rows.
    ///   - matches: What matches the chip being typed, shown in the row that says so.
    ///   - chosenMatch: The match Return chooses.
    ///   - failure: Why the last Add failed, under the rows, or `nil`.
    ///   - canAdd: Whether Add and Add and Open are available.
    ///   - addHelp: Why Add is dimmed, as its tip.
    ///   - isBusy: Whether an Add is under way, which takes no typing.
    ///   - onChooseChip: Chooses a chip, as a click on it does.
    ///   - onChooseMatch: Chooses a match, as a click on it does.
    ///   - onKey: Answers a key and says whether it did; the second value is whether the title's caret is at its end.
    public init(
        typeIcon: QuickAddIcon, typeLabel: Text, @ViewBuilder typeMenu: () -> TypeMenu,
        @ViewBuilder tierMenu: () -> TierMenu,
        words: QuickAddWords, title: Binding<String>, titleSelection: Binding<TextSelection?>, chips: [QuickAddChip],
        chosenChip: Int?, token: Text?, endText: Binding<String>, focus: FocusState<QuickAddFocus?>.Binding,
        keyboard: QuickAddFocus, rows: [QuickAddKeyRow], matches: [QuickAddMatch], chosenMatch: Int, failure: Text?,
        canAdd: Bool,
        addHelp: Text?,
        isBusy: Bool, onChooseChip: @escaping @MainActor (Int) -> Void,
        onChooseMatch: @escaping @MainActor (Int) -> Void, onKey: @escaping @MainActor (QuickAddKey, Bool) -> Bool
    ) {
        self.typeIcon = typeIcon
        self.typeLabel = typeLabel
        self.typeMenu = typeMenu()
        self.tierMenu = tierMenu()
        self.words = words
        self.title = title
        self.titleSelection = titleSelection
        self.chips = chips
        self.chosenChip = chosenChip
        self.token = token
        self.endText = endText
        self.focus = focus
        self.keyboard = keyboard
        self.rows = rows
        self.matches = matches
        self.chosenMatch = chosenMatch
        self.failure = failure
        self.canAdd = canAdd
        self.addHelp = addHelp
        self.isBusy = isBusy
        self.onChooseChip = onChooseChip
        self.onChooseMatch = onChooseMatch
        self.onKey = onKey
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: Spacing.step12) {
                pill
                VStack(alignment: .leading, spacing: Spacing.step16) {
                    line
                    if !rows.isEmpty {
                        VStack(alignment: .leading, spacing: Spacing.tight) {
                            ForEach(rows) { row in keyRow(row) }
                        }
                    }
                    if let failure {
                        failure
                            .textStyle(.callout)
                            .foregroundStyle(DesignColor.destructive)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, Spacing.step16)
            .padding(.bottom, Spacing.step16)
            .padding(.leading, Spacing.step12)
            .padding(.trailing, Spacing.step16)
            Divider().overlay(DesignColor.line)
            foot
        }
        .textStyle(.body)
        .modifier(QuickAddStopKeys(onKey: { key in onKey(key, true) }))
        .scaledFrame(maxWidth: PartSize.quickAdd)
        .floatingSurface(in: RoundedRectangle(cornerRadius: Radius.command, style: .continuous), shadow: .command)
        .disabled(isBusy)
    }

    // MARK: The pill

    private var pill: some View {
        Menu {
            typeMenu.menuItemIcons()
        } label: {
            HStack(spacing: Spacing.step6) {
                TypeIcon(typeIcon.name, family: typeIcon.family, size: PartSize.smallIcon)
                typeLabel
                    .fontWeight(.medium)
                    .foregroundStyle(DesignColor.text)
                SymbolIcon(.chevronUpDown, size: IconSize.crumbChevron)
                    .foregroundStyle(DesignColor.textSecondary)
            }
            .padding(.leading, Spacing.step8)
            .padding(.trailing, Spacing.valueInset)
            .scaledFrame(height: PartSize.control)
            .background(typeIcon.family.color.opacity(0.14), in: Capsule())
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .focused(focus, equals: .type)
        .menuName(typeLabel)
    }

    // MARK: The line

    private var line: some View {
        FlowLayout(spacing: Spacing.step6) {
            titleField
            ForEach(Array(chips.enumerated()), id: \.element.id) { index, chip in
                Button {
                    onChooseChip(index)
                } label: {
                    chipView(chip, isChosen: chosenChip == index)
                }
                .buttonStyle(.plain)
                .focusable(false)
                .accessibilityAddTraits(chosenChip == index ? .isSelected : [])
            }
            endField
        }
        .scaledFrame(minHeight: PartSize.control, alignment: .topLeading)
    }

    private var titleField: some View {
        let empty = title.wrappedValue.isEmpty
        return ZStack(alignment: .leading) {
            // Sizes the field to its words, so the chips follow its last line.
            (empty ? words.placeholder : Text(verbatim: title.wrappedValue + " "))
                .font(titleFont(empty: empty))
                .hidden()
            TextField(text: title, selection: titleSelection, axis: .vertical) { words.placeholder }
                .textFieldStyle(.plain)
                .font(titleFont(empty: empty))
                .focused(focus, equals: .title)
                .modifier(QuickAddKeys(onKey: { key in onKey(key, caretAtEnd) }))
                .takesKeyboard(keyboard == .title)
        }
        .padding(.vertical, titleInset)
    }

    private var caretAtEnd: Bool {
        guard let selection = titleSelection.wrappedValue else { return true }
        switch selection.indices {
        case .selection(let range): return range.isEmpty && range.lowerBound == title.wrappedValue.endIndex
        default: return false
        }
    }

    private var endField: some View {
        HStack(spacing: Spacing.tight) {
            if let token {
                token.foregroundStyle(.accentText)
            }
            ZStack(alignment: .leading) {
                Text(verbatim: endText.wrappedValue + " ").hidden()
                TextField(text: endText) { Text(verbatim: "") }
                    .textFieldStyle(.plain)
                    .focused(focus, equals: .end)
                    .modifier(QuickAddKeys(onKey: { key in onKey(key, true) }))
                    .takesKeyboard(keyboard != .title, showsCaret: keyboard != .chips)
            }
            .frame(minWidth: Spacing.step8)
        }
        .scaledFrame(height: PartSize.control)
    }

    private func chipView(_ chip: QuickAddChip, isChosen: Bool) -> some View {
        HStack(spacing: Spacing.step6) {
            chip.label
                .foregroundStyle(isChosen ? AnyShapeStyle(.accentText) : AnyShapeStyle(DesignColor.textSecondary))
            Text(verbatim: chip.value)
                .fontWeight(.medium)
                .foregroundStyle(DesignColor.text)
                .lineLimit(1)
                .truncationMode(.tail)
                .scaledFrame(maxWidth: PartSize.quickAddChipValue, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
        }
        .lineLimit(1)
        .padding(.horizontal, Spacing.valueInset)
        .scaledFrame(height: PartSize.value)
        .background {
            RoundedRectangle(cornerRadius: Radius.input, style: .continuous)
                .fill(isChosen ? AnyShapeStyle(.accentTint) : AnyShapeStyle(DesignColor.controlFill))
        }
        .overlay {
            if isChosen {
                RoundedRectangle(cornerRadius: Radius.input, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: Spacing.hairline)
            }
        }
        .padding(.vertical, TextScale.points(PartSize.control - PartSize.value, textSize: textSize) / 2)
        .contentShape(.rect)
    }

    // MARK: The key rows

    private func keyRow(_ row: QuickAddKeyRow) -> some View {
        HStack(alignment: .top, spacing: Spacing.step8) {
            HStack(spacing: Spacing.step8) {
                Text(verbatim: row.key)
                    .fontWeight(.semibold)
                    .foregroundStyle(DesignColor.textSecondary)
                    .scaledFrame(minWidth: PartSize.smallControl, alignment: .leading)
                row.label.foregroundStyle(DesignColor.textTertiary)
            }
            .textStyle(.callout)
            .scaledFrame(width: PartSize.quickAddKeyLabel, height: PartSize.quickAddKeyRow, alignment: .leading)
            if row.showsMatches {
                matchList
            } else {
                WholeItemsRow(spacing: Spacing.step4) {
                    ForEach(row.offers) { offer in offerView(offer) }
                }
                .scaledFrame(height: PartSize.quickAddKeyRow)
                .frame(maxWidth: .infinity, alignment: .leading)
                .clipped()
            }
        }
    }

    private func offerView(_ offer: QuickAddOffer) -> some View {
        Button(action: offer.action) {
            HStack(spacing: Spacing.step4) {
                if let icon = offer.icon {
                    TypeIcon(icon.name, family: icon.family, size: IconSize.glyph)
                }
                Text(verbatim: offer.title)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .textStyle(.callout)
            .foregroundStyle(offer.isOn ? DesignColor.text : DesignColor.textSecondary)
            .padding(.horizontal, Spacing.valueInset)
            .scaledFrame(height: PartSize.smallControl)
            .scaledFrame(maxWidth: PartSize.quickAddOffer)
            .background(offer.isOn ? DesignColor.current : .clear, in: Capsule())
            .contentShape(Capsule())
            .fixedSize()
        }
        .buttonStyle(.plain)
        .focusable(false)
    }

    private var matchList: some View {
        VStack(spacing: 0) {
            ForEach(Array(matches.prefix(Self.matchRows).enumerated()), id: \.element.id) { index, match in
                Button {
                    onChooseMatch(index)
                } label: {
                    HStack(spacing: Spacing.related) {
                        if let icon = match.icon {
                            TypeIcon(icon.name, family: icon.family)
                        }
                        Text(verbatim: match.title)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if let detail = match.detail {
                            Text(verbatim: detail)
                                .textStyle(.callout)
                                .foregroundStyle(DesignColor.textTertiary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, Spacing.step8)
                    .scaledFrame(height: RowHeight.compact)
                    .rowFill(index == chosenMatch ? .current : .none, isHovered: false, radius: Radius.row)
                }
                .buttonStyle(.plain)
                .focusable(false)
            }
            Spacer(minLength: 0)
        }
        .scaledFrame(height: RowHeight.compact * CGFloat(Self.matchRows), alignment: .top)
        .padding(.leading, -Spacing.step8)
    }

    // MARK: The foot

    private var foot: some View {
        HStack(spacing: Spacing.step4) {
            Menu {
                tierMenu.menuItemIcons()
            } label: {
                HStack(spacing: Spacing.step6) {
                    words.inWord.foregroundStyle(DesignColor.textSecondary)
                    SymbolIcon(words.tierSymbol, size: IconSize.smallButton)
                        .foregroundStyle(DesignColor.textSecondary)
                    words.tier.foregroundStyle(DesignColor.text)
                    SymbolIcon(.chevronUpDown, size: IconSize.crumbChevron)
                        .foregroundStyle(DesignColor.textSecondary)
                }
                .contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(words.tierHelp)
            .focused(focus, equals: .tier)
            .menuName(words.tier)
            .accessibilityHint(words.tierHelp)
            Spacer(minLength: Spacing.step8)
            if let addText = words.addText {
                Button {
                    _ = onKey(.shiftReturn, true)
                } label: {
                    footWords(addText, keys: "⇧↩", secondary: true)
                }
                .buttonStyle(.plain)
                .focused(focus, equals: .addText)
            }
            HStack(spacing: Spacing.tight) {
                Button {
                    _ = onKey(.returnKey, true)
                } label: {
                    footWords(words.add, keys: "↩", secondary: false)
                }
                .focused(focus, equals: .add)
                .accessibilityHint(whyNotAdding)
                Button {
                    _ = onKey(.commandReturn, true)
                } label: {
                    footWords(words.addAndOpen, keys: "⌘↩", secondary: false)
                }
                .focused(focus, equals: .addAndOpen)
                .accessibilityHint(whyNotAdding)
            }
            .buttonStyle(.plain)
            .disabled(!canAdd)
            .padding(Spacing.tight)
            .surface(DesignColor.raised, in: Capsule(), shadow: .bar)
            .opacity(canAdd ? 1 : ControlFade.iconButton)
            .help(addHelp ?? Text(verbatim: ""))
        }
        .padding(.leading, Spacing.step12)
        .padding(.trailing, Spacing.step6)
        .scaledFrame(height: PartSize.bottomBar)
    }

    /// Why Add is dimmed, which VoiceOver says with the dimmed button.
    private var whyNotAdding: Text {
        canAdd ? Text(verbatim: "") : (addHelp ?? Text(verbatim: ""))
    }

    private func footWords(_ words: Text, keys: String, secondary: Bool) -> some View {
        HStack(spacing: Spacing.step8) {
            words.foregroundStyle(secondary ? DesignColor.textSecondary : DesignColor.text)
            Text(verbatim: keys).foregroundStyle(DesignColor.textTertiary)
        }
        .padding(.horizontal, Spacing.related)
        .scaledFrame(height: PartSize.control)
        .contentShape(Capsule())
    }

    /// The most match rows, which keep their room while matches show.
    public static var matchRows: Int { 3 }

    /// The space above and below the title's first line, which centres it in a control's height.
    private var titleInset: CGFloat {
        let control = TextScale.points(PartSize.control, textSize: textSize)
        return (control - TextStyle.title2.linePoints(textSize: textSize)) / 2
    }

    private func titleFont(empty: Bool) -> Font {
        let font = TextStyle.title2.font(textSize: textSize)
        return empty ? font.weight(.regular) : font
    }
}

/// Sends Quick Add's own keys to whoever answers them, and lets every other key through to the field.
///
/// Only the keys named here are read. `KeyPress` gives a key typed with Option as the key's own character, so a
/// character is never taken from it: the field types what the keyboard layout and its input method make.
private struct QuickAddKeys: ViewModifier {
    let onKey: @MainActor (QuickAddKey) -> Bool

    func body(content: Content) -> some View {
        content.onKeyPress(
            keys: [
                .leftArrow, .rightArrow, .delete, QuickAddKey.deleteKey, .upArrow, .downArrow, .return, .escape, .tab,
                QuickAddKey.backTabKey,
            ],
            phases: .down
        ) { press in
            guard let key = QuickAddKey(press.key, modifiers: press.modifiers) else {
                // The title wraps, so the field would take any other Return as a line break in the title.
                return press.key == .return ? .handled : .ignored
            }
            return onKey(key) ? .handled : .ignored
        }
    }
}

/// Sends Tab, Shift-Tab and Esc to Quick Add from whichever of its controls has the keyboard, so Tab moves from a button
/// on to the next control, either way, and never leaves Quick Add for the window behind it.
private struct QuickAddStopKeys: ViewModifier {
    let onKey: @MainActor (QuickAddKey) -> Bool

    func body(content: Content) -> some View {
        content.onKeyPress(keys: [.tab, QuickAddKey.backTabKey, .escape], phases: .down) { press in
            guard let key = QuickAddKey(press.key, modifiers: press.modifiers) else { return .ignored }
            return onKey(key) ? .handled : .ignored
        }
    }
}

extension QuickAddKey {
    /// The Quick Add key that `key` with `modifiers` stands for, or `nil` for a key Quick Add lets through.
    ///
    /// Only the forms Quick Add answers count: an arrow, Delete or Esc alone; Return alone, with Shift or with
    /// Command; Tab alone, with Shift or with Option. A menu shortcut that is one of these must not take the key while
    /// Quick Add shows. Caps Lock and the keypad and function flags an arrow carries change nothing.
    public init?(_ key: KeyEquivalent, modifiers: EventModifiers) {
        let modifiers = modifiers.intersection([.shift, .control, .option, .command])
        switch (key, modifiers) {
        case (.leftArrow, []): self = .left
        case (.rightArrow, []): self = .right
        case (.delete, []), (Self.deleteKey, []): self = .delete
        case (.upArrow, []): self = .up
        case (.downArrow, []): self = .down
        case (.return, []): self = .returnKey
        case (.return, .shift): self = .shiftReturn
        case (.return, .command): self = .commandReturn
        case (.escape, []): self = .escape
        case (.tab, []): self = .tab
        case (.tab, .shift), (Self.backTabKey, .shift): self = .shiftTab
        case (.tab, .option): self = .optionTab
        default: return nil
        }
    }

    /// The Delete key as `KeyPress` gives it on the Mac: U+007F, where `KeyEquivalent.delete` is U+0008.
    static let deleteKey = KeyEquivalent("\u{7F}")

    /// Shift-Tab as `KeyPress` gives it on the Mac: the back-tab character, U+0019, with Shift, never `KeyEquivalent.tab`.
    static let backTabKey = KeyEquivalent("\u{19}")
}

/// Lays its views out on one line, left to right, and leaves out whole every view that does not fit.
struct WholeItemsRow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let height = sizes.map(\.height).max() ?? 0
        guard let width = proposal.width else {
            return CGSize(
                width: sizes.map(\.width).reduce(0, +) + spacing * CGFloat(max(0, sizes.count - 1)), height: height)
        }
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var full = false
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if full || x + size.width > bounds.maxX + 0.5 {
                full = true
                // Placed past the row's clipped edge, so it is neither seen nor reached.
                subview.place(at: CGPoint(x: bounds.maxX + bounds.width + size.width, y: bounds.minY), proposal: .zero)
                continue
            }
            subview.place(at: CGPoint(x: x, y: bounds.midY - size.height / 2), proposal: ProposedViewSize(size))
            x += size.width + spacing
        }
    }
}

#if DEBUG
// periphery:ignore - its @State is read only through its `$` binding, which Periphery does not count
struct QuickAddGallery: View {
    @State private var title = "Ask about the tile workshop"
    @State private var empty = ""
    @State private var long =
        "Write to the letting agent about the deposit, the boiler service and whether the second bedroom can be painted before we move in"
    @State private var selection: TextSelection?
    @State private var end = ""
    @State private var typing = "lis"
    @FocusState private var focus: QuickAddFocus?

    var body: some View {
        VStack(spacing: Spacing.step24) {
            quick(title: $empty, chips: [], chosen: nil, canAdd: false)
            quick(title: $title, chips: Self.chips, chosen: nil, canAdd: true)
            quick(title: $title, chips: Self.chips, chosen: 2, canAdd: true)
            quick(
                title: $title, chips: [Self.chips[3]], chosen: nil, canAdd: true, token: Text(verbatim: "@"),
                end: $typing, matching: true)
            quick(title: $long, chips: Self.chips, chosen: nil, canAdd: true)
        }
        .padding(Spacing.step24)
        .frame(width: 760)
        .background(DesignColor.desk)
    }

    private static let chips: [QuickAddChip] = [
        .init(id: 0, label: Text(verbatim: "Parent"), value: "Lisbon in May: what we decided"),
        .init(id: 1, label: Text(verbatim: "Tag"), value: "lisbon-2027"),
        .init(id: 2, label: Text(verbatim: "Language"), value: "Portuguese"),
        .init(id: 3, label: Text(verbatim: "Tag"), value: "azulejos"),
    ]

    private func quick(
        title: Binding<String>, chips: [QuickAddChip], chosen: Int?, canAdd: Bool,
        token: Text? = nil, end: Binding<String>? = nil, matching: Bool = false
    ) -> some View {
        let note = QuickAddIcon("lucide:sticky-note", family: .gold)
        let rows: [QuickAddKeyRow] = [
            .init(
                id: 0, key: "⇥", label: Text(verbatim: "Type"),
                offers: ["Note", "Task", "Bookmark", "Highlight", "Event"].enumerated().map { index, name in
                    .init(id: name, title: name, icon: note, isOn: index == 0, action: nothing)
                }),
            .init(
                id: 1, key: "#", label: Text(verbatim: "Tag"),
                offers: ["lisbon-2027", "balcony", "kitchen-refit", "paperwork", "reading"].map {
                    .init(id: $0, title: $0, action: nothing)
                }),
            .init(
                id: 2, key: "@", label: Text(verbatim: "Parent"),
                offers: ["Lisbon in May: what we decided", "Reading list", "Household budget 2026"].map {
                    .init(id: $0, title: $0, icon: note, action: nothing)
                }, showsMatches: matching),
            .init(
                id: 3, key: "/", label: Text(verbatim: "Property"),
                offers: ["Language", "Notes"].map { .init(id: $0, title: $0, action: nothing) }),
        ]
        let matches: [QuickAddMatch] = [
            .init(id: 0, title: "Lisbon in May: what we decided", detail: "Note", icon: note),
            .init(
                id: 1, title: "Lisbon, May 2027", detail: "Collection",
                icon: .init("lucide:layers", family: .sky)),
            .init(id: 2, title: "Packing list for Lisbon", detail: "Note", icon: note),
        ]
        return QuickAdd(
            typeIcon: note, typeLabel: Text(verbatim: "Note"), typeMenu: { EmptyView() }, tierMenu: { EmptyView() },
            words: .init(
                placeholder: Text(verbatim: "New Note"), inWord: Text(verbatim: "In"),
                tier: Text(verbatim: "Library"), tierSymbol: .library, tierHelp: Text(verbatim: "Library or Feed (⌥⇥)"),
                addText: Text(verbatim: "Add Text"), add: Text(verbatim: "Add"),
                addAndOpen: Text(verbatim: "Add and Open")),
            title: title, titleSelection: $selection, chips: chips, chosenChip: chosen, token: token,
            endText: end ?? $end, focus: $focus, keyboard: .title, rows: rows, matches: matching ? matches : [],
            chosenMatch: 0,
            failure: nil, canAdd: canAdd, addHelp: canAdd ? nil : Text(verbatim: "Type a title first"),
            isBusy: false, onChooseChip: { _ in },
            onChooseMatch: { _ in }, onKey: { _, _ in true })
    }
}

#Preview("Light") {
    QuickAddGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    QuickAddGallery().preferredColorScheme(.dark)
}
#endif
