import SwiftUI

/// The bottom bar: one floating capsule, low on the page, whose controls follow what is shown.
///
/// It is 44 high, with its controls 6 in from each end and 2 apart. Put ``BarButton``, ``BarWordButton`` and
/// ``BarValue`` in it, with a ``BarGap`` between groups. A bar that can fold ends in a hairline and the control
/// that folds it to its one control that matters, 32 high. Show a bar only when there is something to control, and
/// place it with `bottomBar(_:)`.
///
/// The bar is solid or Liquid Glass, as the `interfaceStyle` environment value says.
public struct BottomBar<Content: View, Folded: View>: View {
    private let isFolded: Binding<Bool>?
    private let content: Content
    private let folded: Folded

    /// Creates a bar that can fold.
    ///
    /// - Parameters:
    ///   - isFolded: Whether the bar is folded.
    ///   - content: The bar's controls.
    ///   - folded: The one control that stays when the bar is folded, such as play with the time.
    public init(
        isFolded: Binding<Bool>, @ViewBuilder content: () -> Content, @ViewBuilder folded: () -> Folded
    ) {
        self.isFolded = isFolded
        self.content = content()
        self.folded = folded()
    }

    public var body: some View {
        Group {
            if let isFolded, isFolded.wrappedValue {
                HStack(spacing: 0) {
                    folded
                    BarButton(.chevronUp, .showControls, iconSize: 9) { isFolded.wrappedValue = false }
                }
                .padding(.horizontal, Spacing.step4)
                .frame(height: PartSize.bottomBarFolded)
                .environment(\.barIsFolded, true)
            } else {
                HStack(spacing: 2) {
                    content
                    if let isFolded {
                        BarRule()
                        BarButton(.chevronDown, .hideControls, iconSize: 10) { isFolded.wrappedValue = true }
                    }
                }
                .padding(.horizontal, Spacing.step6)
                .frame(height: PartSize.bottomBar)
            }
        }
        .textStyle(.body)
        .foregroundStyle(DesignColor.text)
        .lineLimit(1)
        .fixedSize()
        .floatingSurface(in: Capsule(), shadow: .bar)
    }
}

extension BottomBar where Folded == EmptyView {
    /// Creates a bar that does not fold, such as the selection bar.
    public init(@ViewBuilder content: () -> Content) {
        self.isFolded = nil
        self.content = content()
        self.folded = EmptyView()
    }
}

extension View {
    /// Floats a bottom bar low on this page, in the middle, with 16 clear at each side.
    public func bottomBar(@ViewBuilder _ bar: () -> some View) -> some View {
        overlay(alignment: .bottom) {
            bar()
                .padding(.horizontal, Spacing.step16)
                .padding(.bottom, PartSize.bottomBarLift)
        }
    }
}

extension EnvironmentValues {
    @Entry var barIsFolded = false
}

/// What a button in the bottom bar is for, which sets how it is drawn.
public enum BarButtonRole: Sendable {
    /// An icon alone, bare.
    case plain
    /// The main control, such as play: a gray circle at rest.
    case main
    /// The bin and deleting: red.
    case destructive
}

/// An icon alone in the bottom bar: bare, 32 round, with its name as its tip.
public struct BarButton: View {
    private let symbol: Symbol
    private let name: Words
    private let role: BarButtonRole
    private let isOn: Bool
    private let iconSize: CGFloat
    private let action: @MainActor () -> Void

    /// Creates a button.
    ///
    /// - Parameters:
    ///   - symbol: The button's icon.
    ///   - name: The button's name, for its tip and for assistive apps.
    ///   - role: What the button is for.
    ///   - isOn: Whether the button is switched on, such as Bold in bold text.
    ///   - iconSize: The design's icon size.
    ///   - action: What the button does.
    public init(
        _ symbol: Symbol, _ name: Words, role: BarButtonRole = .plain, isOn: Bool = false, iconSize: CGFloat = 15,
        action: @escaping @MainActor () -> Void
    ) {
        self.symbol = symbol
        self.name = name
        self.role = role
        self.isOn = isOn
        self.iconSize = iconSize
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            SymbolIcon(symbol, size: iconSize)
        }
        .buttonStyle(BarIconButtonStyle(role: role, isOn: isOn))
        .help(Text(name))
        .accessibilityLabel(Text(name))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The one action on a bar that needs its word: an icon and the word on a filled capsule, 32 high.
public struct BarWordButton: View {
    private let symbol: Symbol?
    private let name: Words
    private let isDestructive: Bool
    private let isOn: Bool
    private let action: @MainActor () -> Void

    public init(
        _ name: Words, symbol: Symbol? = nil, isDestructive: Bool = false, isOn: Bool = false,
        action: @escaping @MainActor () -> Void
    ) {
        self.symbol = symbol
        self.name = name
        self.isDestructive = isDestructive
        self.isOn = isOn
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.step6) {
                if let symbol {
                    SymbolIcon(symbol, size: 14)
                }
                Text(name)
            }
        }
        .buttonStyle(BarWordButtonStyle(isDestructive: isDestructive, isOn: isOn))
    }
}

/// A value in the bottom bar that opens a menu or acts: the zoom, the speed, the page or the paragraph's style.
///
/// For a value that opens the Mac's menu, give a `Menu` the ``BarValueButtonStyle`` instead.
public struct BarValue: View {
    private let value: Text
    private let name: Words
    private let isOn: Bool
    private let action: @MainActor () -> Void

    /// Creates a value.
    ///
    /// - Parameters:
    ///   - value: What the value shows, such as "100%".
    ///   - name: What the value is, for assistive apps.
    ///   - isOn: Whether the value's menu is open.
    ///   - action: What a click does.
    public init(_ value: Text, _ name: Words, isOn: Bool = false, action: @escaping @MainActor () -> Void) {
        self.value = value
        self.name = name
        self.isOn = isOn
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            value
        }
        .buttonStyle(BarValueButtonStyle(isOn: isOn))
        .accessibilityLabel(Text(name))
        .accessibilityValue(value)
    }
}

/// The space between two groups of controls in the bottom bar, with no line.
public struct BarGap: View {
    public init() {}

    public var body: some View {
        Color.clear.frame(width: 10, height: 1)
    }
}

/// The one hairline in a bottom bar, before the bar's own control at its end.
public struct BarRule: View {
    public init() {}

    public var body: some View {
        Rectangle()
            .fill(DesignColor.line)
            .frame(width: 1)
            .padding(.vertical, Spacing.step12)
            .padding(.horizontal, Spacing.step8)
    }
}

/// A quiet reading in the bottom bar, such as the time played: tabular figures, so that it does not move.
public struct BarReading: View {
    private let text: Text

    public init(_ text: Text) {
        self.text = text
    }

    public var body: some View {
        text
            .textStyle(.callout)
            .monospacedDigit()
            .foregroundStyle(DesignColor.textSecondary)
            .frame(minWidth: 36)
    }
}

/// The look of an icon alone in the bottom bar.
public struct BarIconButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.barIsFolded) private var isFolded
    private let role: BarButtonRole
    private let isOn: Bool

    public init(role: BarButtonRole = .plain, isOn: Bool = false) {
        self.role = role
        self.isOn = isOn
    }

    public func makeBody(configuration: Configuration) -> some View {
        let side = isFolded ? PartSize.smallControl : PartSize.bottomBarButton
        configuration.label
            .foregroundStyle(role == .destructive ? DesignColor.destructive : DesignColor.text)
            .frame(width: side, height: side)
            .background(fill(isPressed: configuration.isPressed), in: Circle())
            .padding(.horizontal, role == .main && !isFolded ? 2 : 0)
            .contentShape(Circle())
            .opacity(isEnabled ? 1 : 0.3)
    }

    private func fill(isPressed: Bool) -> Color {
        if isOn || isPressed { return DesignColor.current }
        return role == .main && !isFolded ? DesignColor.controlFill : .clear
    }
}

/// The look of the one action on a bottom bar that carries its word.
public struct BarWordButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    private let isDestructive: Bool
    private let isOn: Bool

    public init(isDestructive: Bool = false, isOn: Bool = false) {
        self.isDestructive = isDestructive
        self.isOn = isOn
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isDestructive ? DesignColor.destructive : DesignColor.text)
            .padding(.leading, 10)
            .padding(.trailing, Spacing.step12)
            .frame(height: PartSize.bottomBarButton)
            .background(isOn || configuration.isPressed ? DesignColor.current : DesignColor.controlFill, in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.3)
    }
}

/// The look of a value in the bottom bar.
public struct BarValueButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.barIsFolded) private var isFolded
    private let isOn: Bool

    public init(isOn: Bool = false) {
        self.isOn = isOn
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .monospacedDigit()
            .padding(.horizontal, 9)
            .frame(minWidth: isFolded ? 0 : 40)
            .frame(height: isFolded ? PartSize.smallControl : PartSize.control)
            .background(isOn || configuration.isPressed ? DesignColor.current : .clear, in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.3)
    }
}

#if DEBUG
struct BottomBarGallery: View {
    @State private var isFolded = false
    @State private var foldedIsFolded = true

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step24) {
            BottomBar(isFolded: $isFolded) {
                BarValue(Text(Words.styleBody), .paragraphStyle) {}
                BarGap()
                BarButton(.bold, .bold, isOn: true, iconSize: 13) {}
                BarButton(.italic, .italic, iconSize: 13) {}
                BarButton(.strikethrough, .strikethrough) {}
                BarButton(.link, .link) {}
                BarGap()
                BarButton(.list, .bulletedList) {}
                BarButton(.numberedList, .numberedList) {}
                BarButton(.checklist, .checklist) {}
            } folded: {
                BarButton(.textSize, .formatting, iconSize: 12) {}
            }
            BottomBar(isFolded: $isFolded) {
                BarButton(.skipBack, .skipBack) {}
                BarButton(.play, .play, role: .main, iconSize: 13) {}
                BarButton(.skipForward, .skipForward) {}
                BarReading(Text(verbatim: "1:54"))
                BarReading(Text(verbatim: "3:18"))
                BarValue(Text(verbatim: "1×"), .speed) {}
                BarButton(.fullScreen, .enterFullScreen, iconSize: 13) {}.disabled(true)
            } folded: {
                BarButton(.play, .play, role: .main, iconSize: 10) {}
            }
            BottomBar(isFolded: $isFolded) {
                BarButton(.chevronUp, .previousPage, iconSize: 12) {}.disabled(true)
                BarValue(Text(Words.page(1, of: 3)), .page) {}
                BarButton(.chevronDown, .nextPage, iconSize: 12) {}
                BarGap()
                BarButton(.minus, .zoomOut, iconSize: 12) {}
                BarValue(Text(verbatim: "100%"), .zoom, isOn: true) {}
                BarButton(.plus, .zoomIn, iconSize: 12) {}
            } folded: {
                BarValue(Text(Words.page(1, of: 3)), .page) {}
            }
            HStack(spacing: Spacing.step16) {
                BottomBar(isFolded: $foldedIsFolded) {
                    EmptyView()
                } folded: {
                    BarButton(.play, .play, role: .main, iconSize: 10) {}
                    BarReading(Text(verbatim: "1:54"))
                }
                BottomBar(isFolded: $foldedIsFolded) {
                    EmptyView()
                } folded: {
                    BarValue(Text(Words.page(1, of: 3)), .page) {}
                }
                BottomBar(isFolded: $foldedIsFolded) {
                    EmptyView()
                } folded: {
                    BarValue(Text(Words.fit), .zoom) {}
                }
                BottomBar(isFolded: $foldedIsFolded) {
                    EmptyView()
                } folded: {
                    BarButton(.textSize, .formatting, iconSize: 12) {}
                }
            }
        }
        .padding(Spacing.step32)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") {
    BottomBarGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    BottomBarGallery().preferredColorScheme(.dark)
}

#Preview("Glass") {
    BottomBarGallery().environment(\.interfaceStyle, .glass)
}
#endif
