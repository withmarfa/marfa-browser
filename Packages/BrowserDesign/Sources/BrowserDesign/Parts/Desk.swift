import SwiftUI

extension EnvironmentValues {
    /// The width of the ``Desk`` the view is on, or `nil` before it is measured and where there is no desk.
    @Entry public var deskWidth: CGFloat?
}

extension EnvironmentValues {
    /// Whether the sheets fill the window with no desk round them, as they do under the system's toolbar.
    @Entry var sheetsFillWindow = false
    /// The space a ``PageSheet`` on a ``Desk`` keeps before it: from the desk's edge, or from the sheet before it.
    @Entry var sheetSpacing: CGFloat = 0
}

/// The window's ground: a tinted desk that holds the window's bar and one or more sheets, 8 in from its sides and foot.
///
/// The desk's color is the window tint in the environment. In a window, the desk also sets the window's own
/// background, and with the Standard bar (``WindowBar/standard``) it takes the window's top, where the bar sits. With
/// the Native bar the desk goes: the sheets fill the window under the system's toolbar, which has no band of its own,
/// with a hairline between two of them. Put a ``PageSheet`` in it for each page: the list folded to a column, and the
/// page itself.
public struct Desk<Bar: View, Content: View>: View {
    @Environment(\.windowTint) private var windowTint
    @Environment(\.windowBar) private var windowBar
    @State private var width: CGFloat?
    private let bar: Bar
    private let content: Content

    /// Creates a desk with a bar.
    ///
    /// - Parameters:
    ///   - bar: The window's bar, which shows with the Standard bar only.
    ///   - content: The sheets.
    public init(@ViewBuilder bar: () -> Bar, @ViewBuilder content: () -> Content) {
        self.bar = bar()
        self.content = content()
    }

    public var body: some View {
        switch windowBar {
        case .standard:
            VStack(spacing: 0) {
                bar
                sheets(spacing: Spacing.sheetInset)
                    .padding([.horizontal, .bottom], Spacing.sheetInset)
            }
            .ignoresSafeArea(.container, edges: .top)
            .background(windowTint.deskColor)
            .containerBackground(windowTint.deskColor, for: .window)
        case .native:
            sheets(spacing: Spacing.hairline)
                .background(DesignColor.line)
                .environment(\.sheetsFillWindow, true)
                .containerBackground(DesignColor.sheet, for: .window)
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        }
    }

    private func sheets(spacing: CGFloat) -> some View {
        // Each shown sheet keeps the spacing before itself, so a hidden sheet, which has no width, leaves no gap. The
        // first sheet's spacing is taken back here.
        HStack(spacing: 0) {
            content
        }
        .environment(\.sheetSpacing, spacing)
        .padding(.leading, -spacing)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }, action: { width = $0 })
        .environment(\.deskWidth, width)
    }
}

extension Desk where Bar == EmptyView {
    /// Creates a desk with no bar, such as a sample of one.
    public init(@ViewBuilder content: () -> Content) {
        self.init(bar: { EmptyView() }, content: content)
    }
}

/// A page on the desk: a sheet with a hairline edge and no shadow, which is never tinted.
///
/// Under the system's toolbar, where the desk goes, the sheet fills its part of the window with no edge of its own.
public struct PageSheet<Content: View>: View {
    @Environment(\.sheetsFillWindow) private var fillsWindow
    @Environment(\.interfaceTextSize) private var textSize
    @Environment(\.deskWidth) private var deskWidth
    @Environment(\.sheetSpacing) private var spacing
    private let width: CGFloat?
    private let isHidden: Bool
    private let content: Content

    /// Creates a sheet.
    ///
    /// - Parameters:
    ///   - width: A fixed width at the base text size, for the list folded to a column beside an open item. It grows
    ///     with the interface's text size, up to half the desk, and never falls below `width`. Leave it `nil` for the
    ///     page, which takes the room that is left.
    ///   - isHidden: Whether the sheet is out of the way while another page fills the desk. A hidden sheet keeps its
    ///     place in the view tree and so its state, takes no room and no click, and is not there for the keyboard or
    ///     VoiceOver.
    ///   - content: What the sheet holds.
    public init(width: CGFloat? = nil, isHidden: Bool = false, @ViewBuilder content: () -> Content) {
        self.width = width
        self.isHidden = isHidden
        self.content = content()
    }

    public var body: some View {
        sheet
            .frame(width: isHidden ? 0 : nil)
            .opacity(isHidden ? 0 : 1)
            .disabled(isHidden)
            .allowsHitTesting(!isHidden)
            .accessibilityHidden(isHidden)
            .padding(.leading, isHidden ? 0 : spacing)
    }

    /// How much of the desk a column may take at a large text size, so the page beside it keeps room.
    private static var columnShare: CGFloat { 0.5 }

    /// The column's width at the interface's text size, within the desk's room.
    private var columnWidth: CGFloat? {
        guard let width else { return nil }
        let scaled = TextScale.points(width, textSize: textSize)
        guard let deskWidth else { return scaled }
        return min(scaled, max(width, deskWidth * Self.columnShare))
    }

    @ViewBuilder private var sheet: some View {
        let sheet =
            content
            .frame(minWidth: columnWidth, maxWidth: columnWidth ?? .infinity, maxHeight: .infinity)
            .background(DesignColor.sheet)
        if fillsWindow {
            sheet
        } else {
            sheet
                .clipShape(.rect(cornerRadius: Radius.sheet))
                .overlay {
                    // The hairline sits just outside the sheet, so its curve is drawn one line further out.
                    RoundedRectangle(cornerRadius: Radius.sheet + Spacing.hairline)
                        .inset(by: -Spacing.hairline)
                        .strokeBorder(DesignColor.line, lineWidth: Spacing.hairline)
                        .allowsHitTesting(false)
                }
        }
    }
}

/// A page's column inside a sheet: no wider than its kind allows, with the page's side margins, in the middle.
public struct PageColumn<Content: View>: View {
    private let width: PageWidth
    private let spacing: CGFloat
    private let content: Content

    /// Creates a column.
    ///
    /// - Parameters:
    ///   - width: The kind of page, which sets the column's greatest width.
    ///   - spacing: The space between the parts of the page: 0 for a list, 32 between sections in Your Marfa.
    ///   - content: The page.
    public init(_ width: PageWidth = .list, spacing: CGFloat = 0, @ViewBuilder content: () -> Content) {
        self.width = width
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            content
        }
        .frame(maxWidth: width.rawValue, alignment: .leading)
        .padding(.horizontal, Spacing.pageMargin)
        .frame(maxWidth: .infinity)
    }
}

#if DEBUG
struct DeskGallery: View {
    var body: some View {
        VStack(spacing: Spacing.step16) {
            ForEach(WindowTint.presets, id: \.self) { tint in
                Desk {
                    PageSheet(width: 120) {
                        Text(tint.name ?? .tintSystem)
                            .textStyle(.headline)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    PageSheet {
                        PageColumn(.reading) {
                            Text(verbatim: "Lisbon in May: what we decided")
                                .textStyle(.largeTitle)
                                .padding(.top, Spacing.step32)
                            Text(Words.edited(.now))
                                .textStyle(.callout)
                                .foregroundStyle(DesignColor.textSecondary)
                                .padding(.top, Spacing.step6)
                            Text(verbatim: "Four nights in Lisbon, 14 to 18 May.")
                                .textStyle(.reading)
                                .padding(.top, Spacing.step24)
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(.top, Spacing.sheetInset)
                .environment(\.windowTint, tint)
                .frame(height: 150)
            }
        }
        .foregroundStyle(DesignColor.text)
        .frame(width: 720)
    }
}

#Preview("Light") {
    DeskGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    DeskGallery().preferredColorScheme(.dark)
}
#endif
