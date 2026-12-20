import SwiftUI

/// How big an icon button is.
public enum IconButtonSize: Sendable, CaseIterable {
    /// ``PartSize/control`` round: in the window's bar, an item's bar and a page's title row.
    case regular
    /// ``PartSize/smallControl`` round: at the end of a row, in the panel and in a popover.
    case small

    /// The button's side.
    public var side: CGFloat { self == .regular ? PartSize.control : PartSize.smallControl }

    /// The design's icon size for a symbol in the button.
    public var iconSize: CGFloat { self == .regular ? IconSize.button : IconSize.smallButton }
}

/// What colour an icon button's icon takes.
public enum IconButtonTint: Sendable {
    /// The quiet gray.
    case quiet
    /// Something needs the person: orange, never red.
    case warning
    /// A favourite's star.
    case star

    /// The icon's colour, which is primary while the button is switched on.
    func color(isOn: Bool) -> Color {
        switch self {
        case .warning: DesignColor.needsYou
        case .star: DesignColor.star
        case .quiet: isOn ? DesignColor.text : DesignColor.textSecondary
        }
    }
}

extension View {
    /// Draws this icon as the design's icon button face: ``IconButtonSize/side`` round, in the tint's colour, gray when on.
    ///
    /// The button itself is the system's borderless button with a circular border shape, so the system draws the
    /// press and the focus ring. Only the filled circle of a button that is switched on is the design's own.
    func iconButtonFace(size: IconButtonSize, isOn: Bool, tint: IconButtonTint) -> some View {
        foregroundStyle(tint.color(isOn: isOn))
            .scaledFrame(width: size.side, height: size.side)
            .background(isOn ? DesignColor.current : .clear, in: Circle())
            .contentShape(Circle())
    }
}

/// An icon alone as a button: a bare circle, with its name as its tip, faded while it is disabled.
public struct IconButton: View {
    @Environment(\.isEnabled) private var isEnabled
    private let symbol: Symbol
    private let name: Words
    private let size: IconButtonSize
    private let iconSize: CGFloat?
    private let isOn: Bool
    private let tint: IconButtonTint
    private let action: @MainActor () -> Void

    /// Creates a button.
    ///
    /// - Parameters:
    ///   - symbol: The button's icon.
    ///   - name: The button's name, for its tip and for assistive apps.
    ///   - size: The button's size.
    ///   - iconSize: The design's icon size, when it is not the size's own.
    ///   - isOn: Whether the button is switched on, such as Filter while filters show.
    ///   - tint: The icon's colour.
    ///   - action: What the button does.
    public init(
        _ symbol: Symbol, _ name: Words, size: IconButtonSize = .regular, iconSize: CGFloat? = nil, isOn: Bool = false,
        tint: IconButtonTint = .quiet, action: @escaping @MainActor () -> Void
    ) {
        self.symbol = symbol
        self.name = name
        self.size = size
        self.iconSize = iconSize
        self.isOn = isOn
        self.tint = tint
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            // The system does not fade a borderless button's label, and a fade outside the button misses an
            // offscreen rendering, so the label fades itself.
            SymbolIcon(symbol, size: iconSize ?? size.iconSize)
                .iconButtonFace(size: size, isOn: isOn, tint: tint)
                .opacity(isEnabled ? 1 : ControlFade.iconButton)
        }
        .buttonStyle(.borderless)
        .buttonBorderShape(.circle)
        .help(Text(name))
        .accessibilityLabel(Text(name))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// An icon alone that opens the Mac's own menu, such as More.
///
/// The system draws the menu and does not say when it is open, so the button has no open state. Its label holds its
/// name as text, drawn as the icon alone, so the Mac's menu button and assistive apps name it by that word and never
/// by an item of the menu.
public struct IconMenu<Content: View>: View {
    private let symbol: Symbol
    private let name: Words
    private let size: IconButtonSize
    private let iconSize: CGFloat?
    private let spokenName: Text?
    private let content: Content

    /// An icon menu named by `name`; VoiceOver reads `spokenName` instead where one is given, such as the row the menu
    /// acts on.
    public init(
        _ symbol: Symbol = .more, _ name: Words = .more, size: IconButtonSize = .regular, iconSize: CGFloat? = nil,
        spokenName: Text? = nil, @ViewBuilder content: () -> Content
    ) {
        self.symbol = symbol
        self.name = name
        self.size = size
        self.iconSize = iconSize
        self.spokenName = spokenName
        self.content = content()
    }

    public var body: some View {
        Menu {
            content.menuItemIcons()
        } label: {
            Label {
                Text(name)
            } icon: {
                SymbolIcon(symbol, size: iconSize ?? size.iconSize)
                    .iconButtonFace(size: size, isOn: false, tint: .quiet)
            }
            .labelStyle(IconMenuLabel())
        }
        .menuStyle(.button)
        .modifier(IconMenuStyle(name: spokenName ?? Text(name)))
        .buttonBorderShape(.circle)
        .menuIndicator(.hidden)
        .tint(DesignColor.textSecondary)
        .foregroundStyle(DesignColor.textSecondary)
        .fixedSize()
        .help(Text(name))
    }
}

/// The button style of an icon menu: the system's borderless one, which draws the icon at the system's own size, and,
/// at any other text size, the system's plain menu button around the icon at the size the label gives it, with the
/// borderless style's circle under the pointer.
///
/// The plain menu button keeps the system's element, so an accessibility press or VoiceOver opens the menu at once.
private struct IconMenuStyle: ViewModifier {
    let name: Text
    @Environment(\.interfaceTextSize) private var textSize

    @ViewBuilder func body(content: Content) -> some View {
        if textSize == TextStyle.baseSize {
            content.buttonStyle(.borderless).menuName(name)
        } else {
            content
                .buttonStyle(.plain)
                .modifier(HoverFill(shape: Circle()))
                .menuName(name)
        }
    }
}

/// An icon menu's label, which shows the icon alone.
///
/// At any text size other than the base one, the menu's name stays in the label as text with no width, which the
/// plain menu button needs to take its name from.
private struct IconMenuLabel: LabelStyle {
    @Environment(\.interfaceTextSize) private var textSize

    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        if textSize == TextStyle.baseSize {
            Label(configuration).labelStyle(.iconOnly)
        } else {
            HStack(spacing: 0) {
                configuration.icon
                configuration.title.lineLimit(1).fixedSize().frame(width: 0).clipped()
            }
        }
    }
}

/// The fill a drawn control shows under the pointer while it is enabled.
private struct HoverFill<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .background(isEnabled && isHovered ? DesignColor.hover : .clear, in: shape)
            .contentShape(shape)
            .onHover { isHovered = $0 }
            .animation(Motion.fade(reduceMotion: reduceMotion), value: isHovered)
    }
}

/// The bar's command that is a menu with a primary action, such as New: the system's capsule button.
///
/// The system draws a menu button that has a primary action from its control size, and ignores both the font and the
/// frame its label sets. At any other text size than the base one, the label draws the capsule at the size the text
/// has, in the system's plain menu button, which keeps the menu's own element: a press runs the primary action and
/// Show Menu opens the menu.
private struct BarCommandMenu: ViewModifier {
    let name: Text
    @Environment(\.interfaceTextSize) private var textSize

    @ViewBuilder func body(content: Content) -> some View {
        if textSize == TextStyle.baseSize {
            content
                .menuStyle(.button)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .labelStyle(.titleAndIcon)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel(name)
        } else {
            content
                .menuStyle(.button)
                .buttonStyle(.plain)
                .labelStyle(BarCommandLabel())
                .menuIndicator(.hidden)
                .fixedSize()
                .menuName(name)
        }
    }
}

/// The bar's capsule at a text size where the system draws none: gray, a little darker under the pointer, as the
/// system's bordered button is.
private struct BarCommandLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration)
    }

    private struct Face: View {
        let configuration: Configuration
        @Environment(\.interfaceTextSize) private var textSize

        var body: some View {
            Label {
                configuration.title
            } icon: {
                configuration.icon
            }
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, TextScale.points(Spacing.step12, textSize: textSize))
            .scaledFrame(height: PartSize.control)
            .background(DesignColor.controlFill, in: Capsule())
            .modifier(HoverFill(shape: Capsule()))
        }
    }
}

extension View {
    /// Draws this menu, which has a primary action, as the bar's capsule command: the system's bordered capsule, and at
    /// any other text size than the base one, a capsule drawn to the size of the text.
    ///
    /// - Parameter name: What assistive apps call the menu, which the drawn capsule gives no name of its own.
    public func barCommandMenu(_ name: Text) -> some View {
        modifier(BarCommandMenu(name: name))
    }

    /// Gives a menu the name and the value VoiceOver reads.
    ///
    /// A `Menu` in the plain button style leaves its accessibility label and value off the menu button, so VoiceOver finds
    /// no name. Combining its content into one element gives the name a place to stay.
    func menuName(_ label: Text, value: Text? = nil) -> some View {
        accessibilityElement(children: .combine)
            .accessibilityLabel(label)
            .accessibilityValue(value ?? Text(verbatim: ""))
    }
}

/// What a command button is for, which sets how it is drawn.
public enum CommandKind: Sendable, CaseIterable {
    /// A gray capsule.
    case standard
    /// The one main action: the accent, with its words in medium weight.
    case main
    /// Words alone, in the quiet gray.
    case plain
}

/// A command: the system's capsule button, in the role the design gives it.
///
/// A standard command is the system's `bordered` capsule, the main one is `borderedProminent` in the tint, and a plain
/// one is `borderless`. A command that ends or removes something is always the standard capsule with its words in red,
/// whatever kind it is given, so it never reads as a link. Their height is the system's own for the control size,
/// large or small, and grows with a label that sets a font of its own (``SwiftUI/View/controlFont(isSmall:)``); in a
/// page's head a command is always the large size. A button whose words alone say what it does, at a row's end or in a
/// dialog's foot, is at least 80 wide, so pass `minimumWidth: 0` for a button anywhere else, such as one in a popover.
public struct CommandButton<Label: View>: View {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.commandsAreLarge) private var commandsAreLarge
    private let kind: CommandKind
    private let role: ButtonRole?
    private let isSmall: Bool
    private let minimumWidth: CGFloat
    private let symbol: Symbol?
    private let action: @MainActor () -> Void
    private let label: Label

    /// Creates a command.
    ///
    /// - Parameters:
    ///   - kind: What the command is for.
    ///   - role: The system's role, such as `.destructive` for a command that ends or removes something.
    ///   - isSmall: Whether the command is the small size, for a popover, a row or a foot.
    ///   - minimumWidth: The least width of the command's words.
    ///   - symbol: The icon before the words, 13 square, such as `.plus` for a command that makes something.
    ///   - action: What the command does.
    ///   - label: The command's words.
    public init(
        _ kind: CommandKind = .standard, role: ButtonRole? = nil, isSmall: Bool = false,
        minimumWidth: CGFloat = PartSize.textButtonMinimum, symbol: Symbol? = nil,
        action: @escaping @MainActor () -> Void, @ViewBuilder label: () -> Label
    ) {
        self.kind = role == .destructive ? .standard : kind
        self.role = role
        self.isSmall = isSmall
        self.minimumWidth = minimumWidth
        self.symbol = symbol
        self.action = action
        self.label = label()
    }

    public var body: some View {
        let isSmall = isSmall && !commandsAreLarge
        Button(role: role, action: action) {
            words
                .lineLimit(1)
                .scaledFrame(minWidth: minimumWidth)
                .controlFont(isSmall: isSmall)
        }
        .commandStyle(kind)
        .buttonBorderShape(.capsule)
        .controlSize(isSmall ? .small : .large)
    }
}

extension EnvironmentValues {
    /// Whether every command draws at the large size, as in a page's head.
    @Entry var commandsAreLarge = false
}

extension CommandButton {
    /// The label in the colour the design gives its words, and in the system's own where it gives none.
    @ViewBuilder private var words: some View {
        let content = HStack(spacing: Spacing.step6) {
            if let symbol { SymbolIcon(symbol, size: IconSize.glyph) }
            label
        }
        // The Mac draws a button's destructive role in red only inside menus and alerts, so a command draws the role's
        // red itself, and leaves a disabled one to the system's dimmed words.
        switch kind {
        case _ where role == .destructive && isEnabled: content.foregroundStyle(DesignColor.destructive)
        case .plain: content.foregroundStyle(DesignColor.textSecondary)
        case .standard, .main: content
        }
    }
}

extension CommandButton where Label == Text {
    /// Creates a button for a command, in the role the command has: a destructive command takes the system's
    /// destructive role.
    public init(
        command: Command, _ kind: CommandKind = .standard, isSmall: Bool = false,
        minimumWidth: CGFloat = PartSize.textButtonMinimum, action: @escaping @MainActor () -> Void
    ) {
        self.init(
            kind, role: command.role, isSmall: isSmall, minimumWidth: minimumWidth, action: action
        ) { Text(command.words) }
    }

    /// Creates a command from one of the app's standard words.
    public init(
        _ words: Words, _ kind: CommandKind = .standard, isSmall: Bool = false,
        minimumWidth: CGFloat = PartSize.textButtonMinimum, symbol: Symbol? = nil,
        action: @escaping @MainActor () -> Void
    ) {
        self.init(kind, isSmall: isSmall, minimumWidth: minimumWidth, symbol: symbol, action: action) { Text(words) }
    }
}

extension View {
    /// Gives a button the system style of a command's kind, and its words the design's colour.
    @ViewBuilder fileprivate func commandStyle(_ kind: CommandKind) -> some View {
        switch kind {
        case .main:
            buttonStyle(.borderedProminent).fontWeight(.medium)
        case .standard:
            buttonStyle(.bordered)
        case .plain:
            buttonStyle(.borderless)
        }
    }
}

/// How wide a pop-up is.
public enum PopUpWidth: Sendable {
    /// As wide as its words.
    case fitting
    /// A set width, with its words cut to fit.
    case fixed(CGFloat)
    /// The width of what holds it.
    case full
}

/// A pop-up: the system's own pop-up button, with the choice that is made.
///
/// Put a `Text` (or a `Label`) with a `tag` in the content for each choice, and the system ticks the one chosen.
public struct PopUp<Selection: Hashable, Content: View>: View {
    private let label: Text
    private let selection: Binding<Selection>
    private let width: PopUpWidth
    private let content: Content

    /// Creates a pop-up.
    ///
    /// - Parameters:
    ///   - label: What the pop-up chooses, for assistive apps.
    ///   - selection: The choice that is made.
    ///   - width: How wide the pop-up is.
    ///   - content: One tagged view for each choice.
    public init(
        _ label: Text, selection: Binding<Selection>, width: PopUpWidth = .fitting, @ViewBuilder content: () -> Content
    ) {
        self.label = label
        self.selection = selection
        self.width = width
        self.content = content()
    }

    public var body: some View {
        // The pop-up shows the word of the choice made, which it draws in the font that word sets.
        Picker(selection: selection) {
            content.controlFont()
        } label: {
            label
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .interfaceControlSize()
        .modifier(PopUpFrame(width: width))
    }
}

/// Sets a pop-up's width.
private struct PopUpFrame: ViewModifier {
    let width: PopUpWidth

    func body(content: Content) -> some View {
        switch width {
        case .fitting: content.fixedSize()
        case .fixed(let width): content.buttonSizing(.flexible).scaledFrame(width: width)
        case .full: content.buttonSizing(.flexible).frame(maxWidth: .infinity)
        }
    }
}

/// A field for one value in a row or a popover: the system's rounded text field.
///
/// A multi-line field grows with its words, up to ``multilineLimit`` lines, and keeps each line break as typed.
public struct BoxedTextField: View {
    /// The most lines a multi-line field shows before it scrolls.
    public static let multilineLimit = 8

    private let placeholder: Text
    private let text: Binding<String>
    private let isMultiline: Bool

    public init(_ placeholder: Text, text: Binding<String>, isMultiline: Bool = false) {
        self.placeholder = placeholder
        self.text = text
        self.isMultiline = isMultiline
    }

    public var body: some View {
        Group {
            if isMultiline {
                TextField(text: text, axis: .vertical) { placeholder }
                    .lineLimit(1...Self.multilineLimit)
            } else {
                TextField(text: text) { placeholder }
            }
        }
        .textFieldStyle(.roundedBorder)
    }
}

#if DEBUG
// periphery:ignore - its @State is read only through its `$` binding, which Periphery does not count
struct ControlsGallery: View {
    @State private var text = ""
    @State private var place = PanelPlaceChoice.library
    @State private var how = FilterOperator.isNot

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step24) {
            HStack(spacing: Spacing.step8) {
                IconButton(.filter, .filter, isOn: true, action: nothing)
                IconButton(.filter, .filter, action: nothing)
                IconButton(.starFilled, .addToFavorites, tint: .star, action: nothing)
                IconButton(.warning, .more, tint: .warning, action: nothing)
                IconButton(.close, .dismiss, action: nothing).disabled(true)
                IconButton(.plus, .addFilter, size: .small, action: nothing)
                IconMenu {
                    Button(Words.copyLink.string, action: nothing)
                }
                Menu {
                    Button(Words.copyLink.string, action: nothing)
                } label: {
                    Label(Words.copyLink, symbol: .plus)
                } primaryAction: {
                    nothing()
                }
                .barCommandMenu(Text(Words.copyLink))
            }
            HStack(spacing: Spacing.step8) {
                CommandButton(.done, .main, action: nothing)
                CommandButton(.done, .main, action: nothing).disabled(true)
                CommandButton(.cancel, action: nothing)
                CommandButton(command: .delete, action: nothing)
                CommandButton(command: .emptyBin, isSmall: true, action: nothing)
                CommandButton(.new, symbol: .plus, action: nothing)
                CommandButton(.cancel, .plain, action: nothing).disabled(true)
                CommandButton(.tryAgain, isSmall: true, minimumWidth: 0, action: nothing)
            }
            HStack(spacing: Spacing.step8) {
                PopUp(Text(Words.items), selection: $place) {
                    ForEach(PanelPlaceChoice.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                PopUp(Text(Words.filterIs), selection: $how, width: .fixed(PartSize.filterOperator)) {
                    ForEach(FilterOperator.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                BoxedTextField(Text(Words.search), text: $text).scaledFrame(width: ControlWidth.choice)
            }
            PageSearchField(text: $text, prompt: Words.search.string).scaledFrame(width: ControlWidth.choice)
        }
        .padding(Spacing.step32)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") {
    ControlsGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    ControlsGallery().preferredColorScheme(.dark)
}

#Preview("24 points") {
    ControlsGallery().interfaceTextSize(24)
}
#endif
