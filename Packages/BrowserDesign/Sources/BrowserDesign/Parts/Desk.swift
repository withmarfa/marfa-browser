import SwiftUI

extension EnvironmentValues {
    /// The width of the ``Desk`` the view is on, or `nil` before it is measured and where there is no desk.
    @Entry public var deskWidth: CGFloat?
}

/// The window's ground: a tinted desk that holds one or more sheets, 8 in from its sides and foot.
///
/// The desk's color is the window tint in the environment. In a window, the desk also sets the window's own
/// background, so the bar above the sheets is the same color, and it turns the bar's words white on a deep tint.
/// Put a ``PageSheet`` in it for each page: the list folded to a column, and the page itself.
public struct Desk<Content: View>: View {
    @Environment(\.windowTint) private var windowTint
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @Environment(\.reduceTransparencyOverride) private var reduceTransparencyOverride
    @State private var width: CGFloat?
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        let toolbar = ToolbarGround.resolve(
            tint: windowTint, colorScheme: colorScheme,
            reduceTransparency: reduceTransparencyOverride ?? systemReduceTransparency)
        HStack(spacing: Spacing.sheetInset) {
            content
        }
        .padding([.horizontal, .bottom], Spacing.sheetInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }, action: { width = $0 })
        .environment(\.deskWidth, width)
        .background(windowTint.deskColor)
        .containerBackground(windowTint.deskColor, for: .window)
        .toolbarBackground(windowTint.deskColor, for: .windowToolbar)
        // A bar takes a color scheme of its own only while its background shows.
        .toolbarBackgroundVisibility(toolbar.visibility, for: .windowToolbar)
        .toolbarColorScheme(toolbar.colorScheme, for: .windowToolbar)
    }
}

/// A page on the desk: a sheet with a hairline edge and no shadow, which is never tinted.
public struct PageSheet<Content: View>: View {
    private let width: CGFloat?
    private let content: Content

    /// Creates a sheet.
    ///
    /// - Parameters:
    ///   - width: A fixed width, for the list folded to a column beside an open item. Leave it `nil` for the page,
    ///     which takes the room that is left.
    ///   - content: What the sheet holds.
    public init(width: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.width = width
        self.content = content()
    }

    public var body: some View {
        content
            .frame(minWidth: width, maxWidth: width ?? .infinity, maxHeight: .infinity)
            .background(DesignColor.sheet)
            .clipShape(Self.shape(minimum: Radius.surface))
            .overlay {
                // The hairline sits just outside the sheet, so its curve is drawn half a line further out.
                Self.shape(minimum: Radius.surface + Spacing.hairline / 2)
                    .stroke(DesignColor.line, lineWidth: Spacing.hairline)
                    .padding(-Spacing.hairline / 2)
                    .allowsHitTesting(false)
            }
    }

    /// The sheet's outline: every corner one radius, concentric with the window's corner, and never under `minimum`,
    /// which is all a sheet gets where nothing around it has a rounded corner.
    static func shape(minimum: CGFloat) -> ConcentricRectangle {
        ConcentricRectangle(corners: .concentric(minimum: .fixed(minimum)), isUniform: true)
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
                            Text(Words.edited("today at 09:14"))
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
