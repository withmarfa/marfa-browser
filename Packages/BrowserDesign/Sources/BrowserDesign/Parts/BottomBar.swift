import SwiftUI

/// The bottom bar: one floating capsule, low on the page, whose controls follow what is shown.
///
/// It is ``PartSize/bottomBar`` high, with its controls 6 in from each end and 2 apart. Put ``BarButton``, ``BarWordButton`` and
/// ``BarValue`` in it, with a ``BarGap`` between groups. A bar that can fold ends in a hairline and the control
/// that folds it to its one control that matters, 32 high. Show a bar only when there is something to control, and
/// place it with `bottomBar(_:)`, which keeps 16 clear at each side of the page and tucks a folded bar into the page's
/// bottom trailing corner, out of the way of what is read.
///
/// A bar that would not fit gives up its last group to a ``BarMore`` menu, then the next. Give the bar those
/// narrower forms in `narrow`, each a ``BarForm`` holding a complete set of controls that ends in `BarMore`, the
/// widest first; the bar shows the first that fits. The main control and the bar's own control are in every form and never go.
///
/// The bar is solid or Liquid Glass, as the `interfaceStyle` environment value says.
public struct BottomBar<Content: View, Narrow: View, Folded: View>: View {
    private let isFolded: Binding<Bool>?
    private let hideName: Text
    private let showName: Text
    private let content: Content
    private let narrow: Narrow
    private let folded: Folded
    @FocusState private var focusedToggle: FoldToggle?

    /// The control that folds the bar and the one that opens it again.
    private enum FoldToggle { case fold, open }

    /// Creates a bar that can fold and has narrower forms.
    ///
    /// - Parameters:
    ///   - isFolded: Whether the bar is folded.
    ///   - hideName: The name of the control that folds the bar, for its tip: Hide Controls unless the bar has its own.
    ///   - showName: The name of the control that opens the folded bar: Show Controls unless the bar has its own.
    ///   - content: The bar's controls.
    ///   - narrow: The narrower forms of the controls, as separate views, the widest first.
    ///   - folded: The one control that stays when the bar is folded, such as play in its ring.
    public init(
        isFolded: Binding<Bool>, hideName: Text = Text(Words.hideControls), showName: Text = Text(Words.showControls),
        @ViewBuilder content: () -> Content, @ViewBuilder narrow: () -> Narrow, @ViewBuilder folded: () -> Folded
    ) {
        self.isFolded = isFolded
        self.hideName = hideName
        self.showName = showName
        self.content = content()
        self.narrow = narrow()
        self.folded = folded()
    }

    public var body: some View {
        Group {
            if let isFolded, isFolded.wrappedValue {
                HStack(spacing: 0) {
                    folded
                    BarButton(.chevronUp, name: showName, iconSize: IconSize.crumbChevron) {
                        toggle(isFolded, to: false)
                    }
                    .focused($focusedToggle, equals: .open)
                }
                .padding(.horizontal, Spacing.tight)
                .scaledFrame(height: PartSize.bottomBarFolded)
                .environment(\.barIsFolded, true)
                .bar()
            } else {
                ViewThatFits(in: .horizontal) {
                    controls(content)
                    ForEach(subviews: narrow) { form in
                        controls(form)
                    }
                }
            }
        }
        .motion(value: isFolded?.wrappedValue ?? false)
        .layoutValue(key: BarIsFoldedKey.self, value: isFolded?.wrappedValue ?? false)
    }

    /// Folds or opens the bar.
    ///
    /// When the person did it from the keyboard, focus moves to the control that undoes it, so it does not fall back
    /// to the start of the window.
    private func toggle(_ isFolded: Binding<Bool>, to folds: Bool) {
        let hadFocus = focusedToggle != nil
        isFolded.wrappedValue = folds
        guard hadFocus else { return }
        Task { @MainActor in focusedToggle = folds ? .open : .fold }
    }

    private func controls(_ controls: some View) -> some View {
        HStack(spacing: Spacing.tight) {
            controls
            if let isFolded {
                BarRule()
                BarButton(.chevronDown, name: hideName, iconSize: IconSize.mark) { toggle(isFolded, to: true) }
                    .focused($focusedToggle, equals: .fold)
            }
        }
        .padding(.horizontal, Spacing.step6)
        .scaledFrame(height: PartSize.bottomBar)
        .bar()
    }
}

extension View {
    /// Draws this view as the bottom bar's capsule.
    fileprivate func bar() -> some View {
        textStyle(.body)
            .foregroundStyle(DesignColor.text)
            .lineLimit(1)
            .fixedSize()
            .floatingSurface(in: Capsule(), shadow: .bar)
    }
}

extension BottomBar where Narrow == EmptyView {
    /// Creates a bar that can fold and has one form.
    ///
    /// - Parameters:
    ///   - isFolded: Whether the bar is folded.
    ///   - hideName: The name of the control that folds the bar, for its tip: Hide Controls unless the bar has its own.
    ///   - showName: The name of the control that opens the folded bar: Show Controls unless the bar has its own.
    ///   - content: The bar's controls.
    ///   - folded: The one control that stays when the bar is folded, such as play in its ring.
    public init(
        isFolded: Binding<Bool>, hideName: Text = Text(Words.hideControls), showName: Text = Text(Words.showControls),
        @ViewBuilder content: () -> Content, @ViewBuilder folded: () -> Folded
    ) {
        self.init(
            isFolded: isFolded, hideName: hideName, showName: showName, content: content, narrow: { EmptyView() },
            folded: folded)
    }
}

extension BottomBar where Narrow == EmptyView, Folded == EmptyView {
    /// Creates a bar that does not fold, such as the selection bar.
    public init(@ViewBuilder content: () -> Content) {
        self.isFolded = nil
        self.hideName = Text(Words.hideControls)
        self.showName = Text(Words.showControls)
        self.content = content()
        self.narrow = EmptyView()
        self.folded = EmptyView()
    }
}

/// One narrower form of a bottom bar's controls, for the bar's `narrow` parameter.
///
/// Wrap each form in one, so that the bar takes it as a single choice.
public struct BarForm<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        HStack(spacing: Spacing.tight) { content }
    }
}

/// The menu that holds the controls a narrow bottom bar gave up: an icon, ``PartSize/bottomBarButton`` round, that opens the Mac's own menu.
///
/// Put a `Button` in it for each control that moved, named as its icon's tip. The system does not say when a menu is
/// open, so the button has no open state.
public struct BarMore<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        Menu {
            content.menuItemIcons()
        } label: {
            SymbolIcon(.more, size: IconSize.button)
                .scaledFrame(width: PartSize.bottomBarButton, height: PartSize.bottomBarButton)
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(BarIconButtonStyle())
        .menuIndicator(.hidden)
        .foregroundStyle(DesignColor.text)
        .fixedSize()
        .help(Text(Words.more))
        .menuName(Text(Words.more))
    }
}

extension View {
    /// Floats a bottom bar low on this page: in the middle with 16 clear at each side, or, once it is folded, tucked
    /// into the page's bottom trailing corner, 16 in, clear of a floating panel.
    public func bottomBar(@ViewBuilder _ bar: () -> some View) -> some View {
        modifier(BottomBarPlacement(bar: bar()))
    }
}

private struct BottomBarPlacement<Bar: View>: ViewModifier {
    @Environment(\.floatingPanelRoom) private var panelRoom
    let bar: Bar

    func body(content: Content) -> some View {
        content.overlay {
            BottomBarPlace(trailingRoom: panelRoom) { bar }
        }
    }
}

/// Whether a bottom bar is folded, which its place on the page reads.
struct BarIsFoldedKey: LayoutValueKey {
    static let defaultValue = false
}

/// Where a bottom bar sits on its page.
///
/// A bar says it is folded through ``BarIsFoldedKey``, so it is in its place from the first frame.
struct BottomBarPlace: Layout {
    /// The room a floating panel takes at the page's trailing side.
    var trailingRoom: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            if subview[BarIsFoldedKey.self] {
                subview.place(
                    at: CGPoint(
                        x: bounds.maxX - Spacing.step16 - trailingRoom, y: bounds.maxY - Spacing.step16),
                    anchor: .bottomTrailing, proposal: .unspecified)
            } else {
                let room = ProposedViewSize(width: max(0, bounds.width - 2 * Spacing.step16), height: nil)
                subview.place(
                    at: CGPoint(x: bounds.midX, y: bounds.maxY - PartSize.bottomBarLift), anchor: .bottom,
                    proposal: room)
            }
        }
    }
}

extension EnvironmentValues {
    @Entry var barIsFolded = false
    /// The room a floating panel takes at the trailing side of the page under it, which a folded bottom bar keeps
    /// clear of.
    @Entry var floatingPanelRoom: CGFloat = 0
}

/// What a button in the bottom bar is for, which sets how it is drawn.
public enum BarButtonRole: Sendable {
    /// An icon alone, bare.
    case plain
    /// The main control, such as play: a gray circle at rest.
    case main
}

/// An icon alone in the bottom bar: bare, ``PartSize/bottomBarButton`` round, with its name as its tip.
public struct BarButton: View {
    private let symbol: Symbol
    private let name: Text
    private let role: BarButtonRole
    private let isDestructive: Bool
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
        _ symbol: Symbol, _ name: Words, role: BarButtonRole = .plain, isOn: Bool = false,
        iconSize: CGFloat = IconSize.button, action: @escaping @MainActor () -> Void
    ) {
        self.init(symbol, name: Text(name), role: role, isOn: isOn, iconSize: iconSize, action: action)
    }

    /// Creates a button named in a package's own words, such as the formatting bar's.
    ///
    /// - Parameters:
    ///   - symbol: The button's icon.
    ///   - name: The button's name, for its tip and for assistive apps.
    ///   - role: What the button is for.
    ///   - isOn: Whether the button is switched on, such as Bold in bold text.
    ///   - iconSize: The design's icon size.
    ///   - action: What the button does.
    public init(
        _ symbol: Symbol, name: Text, role: BarButtonRole = .plain, isOn: Bool = false,
        iconSize: CGFloat = IconSize.button, action: @escaping @MainActor () -> Void
    ) {
        self.symbol = symbol
        self.name = name
        self.role = role
        self.isDestructive = false
        self.isOn = isOn
        self.iconSize = iconSize
        self.action = action
    }

    /// Creates a button for a command, with its symbol, its name and its role.
    ///
    /// A destructive command is its symbol in red, on a light red circle under the pointer.
    public init(
        _ command: Command, iconSize: CGFloat = IconSize.button, action: @escaping @MainActor () -> Void
    ) {
        self.symbol = command.symbol
        self.name = Text(command.words)
        self.role = .plain
        self.isDestructive = command.isDestructive
        self.isOn = false
        self.iconSize = iconSize
        self.action = action
    }

    public var body: some View {
        Button(role: isDestructive ? .destructive : nil, action: action) {
            SymbolIcon(symbol, size: iconSize)
        }
        .buttonStyle(BarIconButtonStyle(role: role, isOn: isOn))
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The one action on a bar that needs its word: an icon and the word on a rounded rectangle, ``PartSize/bottomBarButton`` high.
struct BarWordButton: View {
    private let symbol: Symbol?
    private let name: Words
    private let isOn: Bool
    private let action: @MainActor () -> Void

    init(
        _ name: Words, symbol: Symbol? = nil, isOn: Bool = false, action: @escaping @MainActor () -> Void
    ) {
        self.symbol = symbol
        self.name = name
        self.isOn = isOn
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.step6) {
                if let symbol {
                    SymbolIcon(symbol, size: PartSize.smallIcon)
                }
                Text(name)
            }
        }
        .buttonStyle(BarWordButtonStyle(isOn: isOn))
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

/// A value in the bottom bar that opens the Mac's menu of its choices, such as the paragraph's style: the value, then
/// up and down chevrons in the quiet gray.
///
/// Put a `Toggle` in it for each choice, on for the one chosen, so the menu ticks it. The system does not say when a
/// menu is open, so the value has no open state.
///
/// Given every value it can show, it is as wide as the widest of them with its chevrons, so the bar does not move as
/// the value changes. The chevrons follow the value's words, and the room a shorter value leaves is after them.
public struct BarMenuValue<Choices: View>: View {
    private let value: Text
    private let values: [Text]
    private let name: Text
    private let choices: Choices

    /// Creates a value.
    ///
    /// - Parameters:
    ///   - value: What the value shows, such as Body.
    ///   - values: Every value it can show, such as each style's name, which set its width.
    ///   - name: What the value is, for its tip and for assistive apps.
    ///   - choices: The menu's choices.
    public init(_ value: Text, values: [Text] = [], name: Text, @ViewBuilder choices: () -> Choices) {
        self.value = value
        self.values = values
        self.name = name
        self.choices = choices()
    }

    public var body: some View {
        Menu {
            choices.menuItemIcons()
        } label: {
            ZStack(alignment: .leading) {
                ForEach(values.indices, id: \.self) { index in
                    Self.label(values[index]).hidden()
                }
                Self.label(value)
            }
        }
        .menuStyle(.button)
        .buttonStyle(BarValueButtonStyle(opensMenu: true))
        .menuIndicator(.hidden)
        .fixedSize()
        .help(name)
        .menuName(name, value: value)
    }

    static func label(_ value: Text) -> some View {
        HStack(spacing: Spacing.step6) {
            value
            SymbolIcon(.chevronUpDown, size: IconSize.crumbChevron)
                .foregroundStyle(DesignColor.textSecondary)
        }
    }
}

/// The space between two groups of controls in the bottom bar, with no line.
public struct BarGap: View {
    private let width: CGFloat

    public init(width: CGFloat = Spacing.related) { self.width = width }

    public var body: some View {
        Color.clear.frame(width: width, height: Spacing.hairline)
    }
}

/// The one hairline in a bottom bar, before the bar's own control at its end.
struct BarRule: View {
    private let trailing: CGFloat

    init(trailing: CGFloat = Spacing.step6) { self.trailing = trailing }

    var body: some View {
        Rectangle()
            .fill(DesignColor.line)
            .frame(width: Spacing.hairline)
            .padding(.vertical, Spacing.step12)
            .padding(.leading, Spacing.step6)
            .padding(.trailing, trailing)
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
            .scaledFrame(minWidth: 36)
    }
}

/// The look of an icon alone in the bottom bar.
public struct BarIconButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let role: BarButtonRole
    private let isOn: Bool

    public init(role: BarButtonRole = .plain, isOn: Bool = false) {
        self.role = role
        self.isOn = isOn
    }

    public func makeBody(configuration: Configuration) -> some View {
        let isDestructive = configuration.role == .destructive
        let side = PartSize.bottomBarButton
        configuration.label
            .foregroundStyle(isDestructive ? DesignColor.destructive : DesignColor.text)
            .scaledFrame(width: side, height: side)
            .background(fill(isPressed: configuration.isPressed, isDestructive: isDestructive), in: Circle())
            .contentShape(Circle())
            .onHover { hovered = $0 }
            .opacity(isEnabled ? 1 : 0.3)
            .animation(Motion.fade(reduceMotion: reduceMotion), value: hovered)
    }

    private func fill(isPressed: Bool, isDestructive: Bool) -> Color {
        if isOn || isPressed { return DesignColor.current }
        if isEnabled && hovered { return isDestructive ? DesignColor.destructiveHover : DesignColor.hover }
        return role == .main ? DesignColor.controlFill : .clear
    }
}

/// The look of the one action on a bottom bar that carries its word.
struct BarWordButtonStyle: ButtonStyle {
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    private let isOn: Bool

    init(isOn: Bool = false) {
        self.isOn = isOn
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(DesignColor.text)
            .padding(.leading, Spacing.related)
            .padding(.trailing, Spacing.step12)
            .scaledFrame(height: PartSize.bottomBarButton)
            .background(
                isOn || configuration.isPressed
                    ? DesignColor.current
                    : (hovered && isEnabled ? DesignColor.controlFillStrong : DesignColor.controlFill),
                in: RoundedRectangle(cornerRadius: Radius.row)
            )
            .contentShape(RoundedRectangle(cornerRadius: Radius.row))
            .onHover { hovered = $0 }
            .opacity(isEnabled ? 1 : 0.3)
            .animation(Motion.fade(reduceMotion: reduceMotion), value: hovered)
    }
}

/// The look of a value in the bottom bar.
public struct BarValueButtonStyle: ButtonStyle {
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.barIsFolded) private var isFolded
    private let isOn: Bool
    private let opensMenu: Bool

    /// Creates the look.
    ///
    /// - Parameters:
    ///   - isOn: Whether the value's menu is open.
    ///   - opensMenu: Whether the value carries the chevrons of a menu, as ``BarMenuValue`` does, which sets it 10 in
    ///     at the left and 8 at the right, as wide as its words.
    public init(isOn: Bool = false, opensMenu: Bool = false) {
        self.isOn = isOn
        self.opensMenu = opensMenu
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .monospacedDigit()
            .padding(.leading, opensMenu ? Spacing.related : Spacing.valueInset)
            .padding(.trailing, opensMenu ? Spacing.step8 : Spacing.valueInset)
            .scaledFrame(minWidth: isFolded || opensMenu ? 0 : 40)
            .scaledFrame(height: PartSize.bottomBarButton)
            .background(
                isOn || configuration.isPressed
                    ? DesignColor.current : (hovered && isEnabled ? DesignColor.hover : .clear), in: Capsule()
            )
            .onHover { hovered = $0 }
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.3)
            .animation(Motion.fade(reduceMotion: reduceMotion), value: hovered)
    }
}

#if DEBUG
// periphery:ignore - its @State is read only through its `$` binding, which Periphery does not count
struct BottomBarGallery: View {
    @State private var isFolded = false
    @State private var foldedIsFolded = true

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step24) {
            BottomBar(isFolded: $isFolded) {
                BarButton(.skipBack, .skipBack) {}
                BarButton(.play, .play, role: .main, iconSize: IconSize.glyph) {}
                BarButton(.skipForward, .skipForward) {}
                BarReading(Text(verbatim: "1:54"))
                BarReading(Text(verbatim: "3:18"))
                BarValue(Text(verbatim: "1×"), .speed) {}
                BarButton(.fullScreen, .enterFullScreen, iconSize: IconSize.glyph) {}.disabled(true)
            } folded: {
                Button {
                } label: {
                    PlayRing(isPlaying: false, played: 0.38)
                }
                .buttonStyle(BarIconButtonStyle())
                .accessibilityLabel(Text(Words.play))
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
                    Button {
                    } label: {
                        PlayRing(isPlaying: false, played: 0.38)
                    }
                    .buttonStyle(BarIconButtonStyle())
                    .accessibilityLabel(Text(Words.play))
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
