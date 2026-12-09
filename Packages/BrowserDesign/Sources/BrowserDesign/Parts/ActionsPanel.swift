import SwiftUI

/// What a person can do with the result chosen in the palette, on ⌘J.
///
/// The item's type icon and name are a quiet line at the top; the actions follow, in groups split by hairlines; the
/// field is plain under a hairline at the foot, with no ring, because the panel is the surface that has the keyboard.
/// It is 300 wide with corners of 12, solid on the menu ground with the menu's shadow, so it is never glass on glass
/// over a glass palette. Ten actions show; more scroll above the field, which stays.
///
/// Show and hide it with ``actionsMotion(isShown:)``: one value drives both ways, so a second ⌘J or Esc part way
/// reverses from where the panel is.
public struct ActionsPanel<Rows: View, Field: View>: View {
    /// The item the actions act on.
    public struct Item {
        let icon: String?
        let family: TypeFamily
        let title: Text

        /// Creates the item.
        ///
        /// - Parameters:
        ///   - icon: The type's icon ID as Marfa gives it.
        ///   - family: The type's family.
        ///   - title: The item's name.
        public init(icon: String?, family: TypeFamily, title: Text) {
            self.icon = icon
            self.family = family
            self.title = title
        }
    }

    private let item: Item?
    private let rows: Rows
    private let field: Field

    /// Creates the panel.
    ///
    /// - Parameters:
    ///   - item: The item, shown as the quiet line at the top, or `nil` for no line.
    ///   - rows: The actions: ``ActionsRow``, with an ``ActionsSeparator`` between groups, or a ``PaletteQuietLine``
    ///     when none matches.
    ///   - field: The field, a ``PaletteTextField`` in the Actions panel's place.
    public init(item: Item?, @ViewBuilder rows: () -> Rows, @ViewBuilder field: () -> Field) {
        self.item = item
        self.rows = rows()
        self.field = field()
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.float)
        VStack(alignment: .leading, spacing: 0) {
            if let item {
                HStack(spacing: Spacing.step8) {
                    TypeIcon(item.icon, family: item.family, size: PartSize.smallIcon)
                    item.title.lineLimit(1)
                }
                .textStyle(.callout)
                .foregroundStyle(DesignColor.textSecondary)
                .padding(.horizontal, Spacing.step8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .scaledFrame(minHeight: RowHeight.small, alignment: .leading)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { rows }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scaledFrame(maxHeight: RowHeight.small * CGFloat(PartSize.actionsRows))
            .fixedSize(horizontal: false, vertical: true)
            Rectangle().fill(DesignColor.line).frame(height: Spacing.hairline)
                .padding(.horizontal, -Spacing.step6)
                .padding(.top, Spacing.step6)
            field
                .padding(.horizontal, Spacing.statusInset - Spacing.step6)
                .scaledFrame(height: PartSize.actionsField)
                .padding(.bottom, -Spacing.step6)
        }
        .padding(Spacing.step6)
        .scaledFrame(width: PartSize.actionsPanel)
        .surface(DesignColor.menuBackground, in: shape, shadow: .menu)
    }
}

/// One action in the Actions panel, 28 high: its symbol, its name and its keys.
///
/// The chosen action takes the current fill. An action in the destructive role is drawn in the destructive colour.
/// The command's symbol shows as the app's menus show theirs (`menuIcons`).
public struct ActionsRow: View {
    private let command: Command
    private let title: Text
    private let shortcut: ShortcutKeys?
    private let isChosen: Bool
    private let action: @MainActor () -> Void
    @Environment(\.menuIcons) private var menuIcons

    /// Creates the row.
    ///
    /// - Parameters:
    ///   - command: The command, which gives the symbol, the role and, unless `title` is given, the words.
    ///   - title: The words, where they are not the command's own.
    ///   - shortcut: The keys that run it, or `nil` for none.
    ///   - isChosen: Whether the row is the chosen one, which Return runs.
    ///   - action: Runs it.
    public init(
        _ command: Command, title: Text? = nil, shortcut: ShortcutKeys?, isChosen: Bool,
        action: @escaping @MainActor () -> Void
    ) {
        self.command = command
        self.title = title ?? Text(command.words)
        self.shortcut = shortcut
        self.isChosen = isChosen
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.step8) {
                if menuIcons == .shown {
                    SymbolIcon(command.symbol, size: IconSize.formatting, box: PartSize.icon)
                        .foregroundStyle(command.isDestructive ? DesignColor.destructive : DesignColor.textSecondary)
                }
                title
                    .textStyle(.body)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(command.isDestructive ? DesignColor.destructive : DesignColor.text)
                if let shortcut { ShortcutText(shortcut, isQuiet: isChosen) }
            }
            .padding(.leading, Spacing.step8)
            .padding(.trailing, Spacing.step6)
            .scaledFrame(height: RowHeight.small)
            .rowFill(isChosen ? .current : .none, isHovered: false, radius: Radius.field)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// The hairline between two groups of actions.
public struct ActionsSeparator: View {
    public init() {}

    public var body: some View {
        Rectangle()
            .fill(DesignColor.line)
            .frame(height: Spacing.hairline)
            .padding(.horizontal, Spacing.step8)
            .padding(.vertical, Spacing.step6)
    }
}

/// How the Actions panel opens and closes: one motion that plays forward to open and backward to close.
///
/// Only the panel moves. It scales from 0.94 to 1 about its bottom trailing corner, over the Actions button, and fades
/// in, over 180 ms on a curve with no bounce; closing plays the same path back. With Reduce Motion it only fades.
public enum ActionsMotion {
    /// How long the panel takes to open or close.
    public static let duration: TimeInterval = 0.18
    /// How small the panel is while it is closed.
    public static let closedScale: CGFloat = 0.94
    /// The curve both ways, which keeps its speed when it is reversed part way.
    public static let animation: Animation = .smooth(duration: duration)
}

extension View {
    /// Shows or hides this Actions panel with its own motion, and keeps it out of reach of the pointer, the Tab key and
    /// assistive apps while it is hidden.
    ///
    /// Keep the panel in the view while the palette shows, and give its field the keyboard with the same value, so a
    /// key pressed straight after ⌘J reaches the panel's field.
    public func actionsMotion(isShown: Bool) -> some View {
        modifier(ActionsMotionModifier(isShown: isShown))
    }
}

private struct ActionsMotionModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isShown: Bool

    func body(content: Content) -> some View {
        content
            .scaleEffect(
                isShown || reduceMotion ? 1 : ActionsMotion.closedScale, anchor: .bottomTrailing
            )
            .opacity(isShown ? 1 : 0)
            .allowsHitTesting(isShown)
            .disabled(!isShown)
            .accessibilityHidden(!isShown)
            .animation(ActionsMotion.animation, value: isShown)
    }
}

#if DEBUG
struct ActionsPanelGallery: View {
    var body: some View {
        HStack(alignment: .bottom, spacing: Spacing.step32) {
            panel(query: "", rows: true)
            panel(query: "co", rows: true)
            panel(query: "export", rows: false)
        }
        .padding(Spacing.step24)
        .background(DesignColor.desk)
    }

    private func panel(query: String, rows: Bool) -> some View {
        ActionsPanel(
            item: .init(icon: "lucide:bookmark", family: .clay, title: Text(verbatim: "Tram 28: the full route"))
        ) {
            if !rows {
                PaletteQuietLine(Text(Words.noResults))
            } else if query.isEmpty {
                ActionsRow(.open, shortcut: ShortcutKeys("\r"), isChosen: true, action: nothing)
                ActionsRow(.openInNewWindow, shortcut: ShortcutKeys("\r", .command), isChosen: false, action: nothing)
                ActionsRow(
                    .copyLink, shortcut: ShortcutKeys("c", [.option, .shift, .command]), isChosen: false,
                    action: nothing)
                ActionsRow(.addToFavourites, shortcut: ShortcutKeys("d", .command), isChosen: false, action: nothing)
                ActionsSeparator()
                ActionsRow(.moveToBin, shortcut: ShortcutKeys("\u{7F}", .command), isChosen: false, action: nothing)
            } else {
                ActionsRow(
                    .copyLink, shortcut: ShortcutKeys("c", [.option, .shift, .command]), isChosen: true, action: nothing
                )
            }
        } field: {
            PaletteTextField(text: .constant(query), prompt: .searchActionsPrompt, in: .actions)
        }
    }
}

#Preview("Light") {
    ActionsPanelGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    ActionsPanelGallery().preferredColorScheme(.dark)
}
#endif
