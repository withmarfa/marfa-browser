import SwiftUI

/// How big an icon button is.
public enum IconButtonSize: Sendable, CaseIterable {
    /// 28 round: in the window's bar, an item's bar and a page's title row.
    case regular
    /// 24 round: at the end of a row, in the panel and in a popover.
    case small

    /// The button's side.
    public var side: CGFloat { self == .regular ? PartSize.control : PartSize.smallControl }

    /// The design's icon size for a symbol in the button.
    public var iconSize: CGFloat { self == .regular ? 15 : 12 }
}

/// What colour an icon button's icon takes.
public enum IconButtonTint: Sendable {
    /// The quiet gray.
    case quiet
    /// Something needs the person: orange, never red.
    case warning
    /// A favourite's star.
    case star
}

/// The look of an icon button: a bare circle that is gray while it is pressed or switched on.
public struct IconButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    private let size: IconButtonSize
    private let isOn: Bool
    private let tint: IconButtonTint

    public init(size: IconButtonSize = .regular, isOn: Bool = false, tint: IconButtonTint = .quiet) {
        self.size = size
        self.isOn = isOn
        self.tint = tint
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .iconButtonLook(size: size, isOn: isOn || configuration.isPressed, tint: tint)
            .opacity(isEnabled ? 1 : 0.3)
    }
}

extension View {
    /// Draws this icon as the design's icon button: 28 or 24 round, gray when on, in the tint's colour.
    func iconButtonLook(size: IconButtonSize, isOn: Bool, tint: IconButtonTint) -> some View {
        foregroundStyle(
            tint == .warning
                ? DesignColor.needsYou
                : tint == .star ? DesignColor.star : isOn ? DesignColor.text : DesignColor.textSecondary
        )
        .frame(width: size.side, height: size.side)
        .background(isOn ? DesignColor.current : .clear, in: Circle())
        .contentShape(Circle())
    }
}

/// An icon alone as a button: a bare circle, with its name as its tip.
public struct IconButton: View {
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
            SymbolIcon(symbol, size: iconSize ?? size.iconSize)
        }
        .buttonStyle(IconButtonStyle(size: size, isOn: isOn, tint: tint))
        .help(Text(name))
        .accessibilityLabel(Text(name))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// An icon alone that opens the Mac's own menu, such as More.
///
/// The system draws the menu and does not say when it is open, so the button has no open state.
public struct IconMenu<Content: View>: View {
    private let symbol: Symbol
    private let name: Words
    private let size: IconButtonSize
    private let iconSize: CGFloat?
    private let content: Content

    public init(
        _ symbol: Symbol = .more, _ name: Words = .more, size: IconButtonSize = .regular, iconSize: CGFloat? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.symbol = symbol
        self.name = name
        self.size = size
        self.iconSize = iconSize
        self.content = content()
    }

    public var body: some View {
        Menu {
            content
        } label: {
            SymbolIcon(symbol, size: iconSize ?? size.iconSize)
                .iconButtonLook(size: size, isOn: false, tint: .quiet)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(Text(name))
        .accessibilityLabel(Text(name))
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
    /// Deleting: red words.
    case destructive
}

/// How a command button is drawn in one state, worked out apart from the view so that it can be tested.
public struct CommandLook: Equatable, Sendable {
    public enum Fill: Equatable, Sendable {
        case none, gray, accent
    }

    public enum Ink: Equatable, Sendable {
        case primary, secondary, tertiary, onAccent, destructive
    }

    public var fill: Fill
    public var words: Ink
    public var isMedium: Bool
    public var opacity: Double

    /// The look of a button of a kind, available or not.
    ///
    /// An unavailable main button turns gray with tertiary words, so it never reads as the accent. Any other
    /// unavailable button fades.
    public static func of(_ kind: CommandKind, isEnabled: Bool) -> CommandLook {
        switch (kind, isEnabled) {
        case (.main, true): CommandLook(fill: .accent, words: .onAccent, isMedium: true, opacity: 1)
        case (.main, false): CommandLook(fill: .gray, words: .tertiary, isMedium: false, opacity: 1)
        case (.standard, _): CommandLook(fill: .gray, words: .primary, isMedium: false, opacity: isEnabled ? 1 : 0.4)
        case (.plain, _): CommandLook(fill: .none, words: .secondary, isMedium: false, opacity: isEnabled ? 1 : 0.4)
        case (.destructive, _):
            CommandLook(fill: .gray, words: .destructive, isMedium: false, opacity: isEnabled ? 1 : 0.4)
        }
    }
}

/// The look of a command: a capsule, 28 high, or 24 for a small one.
///
/// A button whose words alone say what it does, at a row's end or in a dialog's foot, is at least 80 wide, so
/// pass `minimumWidth: 0` for a button anywhere else, such as one in a popover.
public struct CommandButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    private let kind: CommandKind
    private let isSmall: Bool
    private let minimumWidth: CGFloat

    public init(
        _ kind: CommandKind = .standard, isSmall: Bool = false, minimumWidth: CGFloat = PartSize.textButtonMinimum
    ) {
        self.kind = kind
        self.isSmall = isSmall
        self.minimumWidth = minimumWidth
    }

    public func makeBody(configuration: Configuration) -> some View {
        let look = CommandLook.of(kind, isEnabled: isEnabled)
        configuration.label
            .textStyle(isSmall ? .callout : .body)
            .fontWeight(look.isMedium ? .medium : nil)
            .foregroundStyle(words(look.words))
            .lineLimit(1)
            .padding(.horizontal, isSmall ? 10 : Spacing.step12)
            .frame(minWidth: minimumWidth, minHeight: height)
            .frame(height: height)
            .background(fill(look.fill, isPressed: configuration.isPressed), in: Capsule())
            .contentShape(Capsule())
            .opacity(look.opacity)
    }

    private var height: CGFloat { isSmall ? PartSize.smallControl : PartSize.control }

    private func words(_ words: CommandLook.Ink) -> Color {
        switch words {
        case .primary: DesignColor.text
        case .secondary: DesignColor.textSecondary
        case .tertiary: DesignColor.textTertiary
        case .onAccent: DesignColor.onAccent
        case .destructive: DesignColor.destructive
        }
    }

    private func fill(_ fill: CommandLook.Fill, isPressed: Bool) -> AnyShapeStyle {
        switch fill {
        case .accent: AnyShapeStyle(.tint.opacity(isPressed ? 0.8 : 1))
        case .gray: AnyShapeStyle(isPressed ? DesignColor.controlFillStrong : DesignColor.controlFill)
        case .none: AnyShapeStyle(isPressed ? DesignColor.current : .clear)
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

/// A pop-up: what is chosen, and the Mac's own menu behind it. 26 high, at 13 point, on the gray control fill.
///
/// Put a `Picker` with an inline style in the content for a choice that ticks the one chosen.
public struct PopUp<Content: View>: View {
    private let label: Text
    private let symbol: Symbol?
    private let width: PopUpWidth
    private let content: Content

    /// Creates a pop-up.
    ///
    /// - Parameters:
    ///   - label: What is chosen.
    ///   - symbol: An icon before it, such as the place's.
    ///   - width: How wide the pop-up is.
    ///   - content: The menu's items.
    public init(
        _ label: Text, symbol: Symbol? = nil, width: PopUpWidth = .fitting, @ViewBuilder content: () -> Content
    ) {
        self.label = label
        self.symbol = symbol
        self.width = width
        self.content = content()
    }

    public var body: some View {
        Menu {
            content
        } label: {
            HStack(spacing: Spacing.step6) {
                if let symbol {
                    SymbolIcon(symbol, size: 13)
                        .foregroundStyle(DesignColor.textSecondary)
                }
                label
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: isFull ? .infinity : nil, alignment: .leading)
                SymbolIcon(.chevronUpDown, size: PartSize.chevron)
            }
            .textStyle(.body)
            .foregroundStyle(DesignColor.text)
            .padding(.leading, 9)
            .padding(.trailing, Spacing.step6)
            .frame(width: fixedWidth, height: PartSize.value)
            .frame(maxWidth: isFull ? .infinity : nil)
            .background(DesignColor.controlFill, in: .rect(cornerRadius: Radius.input))
            .contentShape(.rect(cornerRadius: Radius.input))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize(horizontal: !isFull, vertical: true)
    }

    private var isFull: Bool {
        if case .full = width { true } else { false }
    }

    private var fixedWidth: CGFloat? {
        if case .fixed(let width) = width { width } else { nil }
    }
}

/// A field for one value in a row or a popover: 26 high, at 13 point, with the words typed in a rounded box.
public struct BoxedTextField: View {
    @FocusState private var isFocused: Bool
    private let placeholder: Text
    private let text: Binding<String>

    public init(_ placeholder: Text, text: Binding<String>) {
        self.placeholder = placeholder
        self.text = text
    }

    public var body: some View {
        TextField(text: text) {
            placeholder
        }
        .textFieldStyle(.plain)
        .textStyle(.body)
        .focused($isFocused)
        .padding(.horizontal, Spacing.step8)
        .frame(height: PartSize.value)
        .background(DesignColor.raised, in: .rect(cornerRadius: Radius.input))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.input)
                .strokeBorder(isFocused ? AnyShapeStyle(.tint) : AnyShapeStyle(DesignColor.lineStrong), lineWidth: 1)
        }
        .background {
            if isFocused {
                RoundedRectangle(cornerRadius: Radius.input).stroke(.accentTint, lineWidth: 4)
            }
        }
    }
}

#if DEBUG
struct ControlsGallery: View {
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step24) {
            HStack(spacing: Spacing.step8) {
                IconButton(.filter, .filter, isOn: true, action: nothing)
                IconButton(.filter, .filter, action: nothing)
                IconButton(.starFilled, .addToFavourites, tint: .star, action: nothing)
                IconButton(.warning, .more, tint: .warning, action: nothing)
                IconButton(.close, .dismiss, action: nothing).disabled(true)
                IconButton(.plus, .addFilter, size: .small, action: nothing)
                IconMenu {
                    Button(Words.copyLink.string, action: nothing)
                }
            }
            HStack(spacing: Spacing.step8) {
                Button(Words.done.string, action: nothing).buttonStyle(CommandButtonStyle(.main))
                Button(Words.done.string, action: nothing).buttonStyle(CommandButtonStyle(.main)).disabled(true)
                Button(Words.cancel.string, action: nothing).buttonStyle(CommandButtonStyle())
                Button(Words.delete.string, action: nothing).buttonStyle(CommandButtonStyle(.destructive))
                Button(Words.cancel.string, action: nothing).buttonStyle(CommandButtonStyle(.plain)).disabled(true)
                Button(Words.tryAgain.string, action: nothing)
                    .buttonStyle(CommandButtonStyle(isSmall: true, minimumWidth: 0))
            }
            HStack(spacing: Spacing.step8) {
                PopUp(Text(Words.library), symbol: .library) {
                    Button(Words.library.string, action: nothing)
                    Button(Words.feed.string, action: nothing)
                }
                PopUp(Text(Words.filterIsNot), width: .fixed(108)) {
                    Button(Words.filterIs.string, action: nothing)
                }
                BoxedTextField(Text(Words.search), text: $text).frame(width: ControlWidth.choice)
            }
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
#endif
