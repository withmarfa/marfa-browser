import SwiftUI

/// The window's bar: ``PartSize/bar`` high on the desk, with the window's buttons, the way round the app, the search field in the
/// middle of the room left, and the commands at the end.
///
/// Every slot is always there, so nothing on the bar moves on its own: a command with nothing to do is dimmed, never
/// taken away. When the window is too narrow for the places and a field of at least 300, the places fold into one
/// menu and the field's width drops to 300. The bar never wraps.
///
/// The bar draws on the desk, so put it in the ``Desk``'s bar. It places the window's buttons in its first 86 points,
/// and on a deep window tint it turns its words white.
public struct BarRow<Navigation: View, Places: View, FoldedPlaces: View, Field: View, Trailing: View>: View {
    @Environment(\.windowTint) private var windowTint
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.interfaceTextSize) private var textSize
    @State private var room = PartSize.windowButtons
    @State private var width: CGFloat = 0
    @State private var navigationWidth: CGFloat = 0
    @State private var placesWidth: CGFloat = 0
    @State private var trailingWidth: CGFloat = 0
    private let navigation: Navigation
    private let places: Places
    private let foldedPlaces: FoldedPlaces
    private let field: Field
    private let trailing: Trailing

    /// Creates the bar.
    ///
    /// - Parameters:
    ///   - navigation: Back and Forward.
    ///   - places: The places side by side.
    ///   - foldedPlaces: The places as one menu that names the current one, for a narrow window.
    ///   - field: The search field.
    ///   - trailing: The commands at the end, 6 apart.
    public init(
        @ViewBuilder navigation: () -> Navigation, @ViewBuilder places: () -> Places,
        @ViewBuilder foldedPlaces: () -> FoldedPlaces, @ViewBuilder field: () -> Field,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.navigation = navigation()
        self.places = places()
        self.foldedPlaces = foldedPlaces()
        self.field = field()
        self.trailing = trailing()
    }

    public var body: some View {
        let isNarrow = BarRowRule.isNarrow(
            width: width, room: room, navigation: navigationWidth, places: placesWidth, trailing: trailingWidth)
        let height = TextScale.points(PartSize.bar, textSize: textSize)
        BarLayout(
            room: room, fieldWidest: isNarrow ? PartSize.barFieldNarrow : PartSize.barField, height: height,
            fieldHeight: TextScale.points(PartSize.control, textSize: textSize)
        ) {
            HStack(spacing: Spacing.placesLead) {
                navigation
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.width }, action: { navigationWidth = $0 })
                if isNarrow { foldedPlaces } else { places }
            }
            .fixedSize()
            field
            HStack(spacing: Spacing.step6) {
                trailing
            }
            .fixedSize()
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }, action: { trailingWidth = $0 })
        }
        // The places as they stand side by side, measured while they are folded too, to know when they fit again.
        .background(alignment: .leading) {
            places
                .fixedSize()
                .hidden()
                .onGeometryChange(for: CGFloat.self, of: { $0.size.width }, action: { placesWidth = $0 })
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }, action: { width = $0 })
        .foregroundStyle(DesignColor.text)
        .textStyle(.body)
        .windowButtons(centredIn: height, room: $room)
        .modifier(BarScheme(scheme: windowTint.barColorScheme(in: colorScheme)))
    }
}

/// Turns the bar's words white on a deep tint, as the design's deep rule does.
private struct BarScheme: ViewModifier {
    let scheme: ColorScheme?

    func body(content: Content) -> some View {
        if let scheme {
            content.environment(\.colorScheme, scheme).environment(\.barIsOnDeepTint, true)
        } else {
            content
        }
    }
}

/// When the bar folds its places, and where its groups go.
enum BarRowRule {
    /// Where Back starts: after the window's buttons, or as far in as the bar's end in full screen, where the window's
    /// buttons take no room.
    static func leadingInset(room: CGFloat) -> CGFloat {
        max(room, Spacing.barEnd)
    }

    /// Whether the places fold: when, side by side, they would leave the field less than its narrow width.
    static func isNarrow(
        width: CGFloat, room: CGFloat, navigation: CGFloat, places: CGFloat, trailing: CGFloat
    ) -> Bool {
        guard width > 0 else { return false }
        let wide =
            leadingInset(room: room) + navigation + Spacing.placesLead + places + trailing + 2 * Spacing.barGroup
            + Spacing.barEnd
        return wide + PartSize.barFieldNarrow > width
    }

    /// Where the bar's three groups go across `width`.
    ///
    /// The field takes up to `fieldWidest`, and at least 160, and sits in the middle of the bar less its end inset, as
    /// the design centres it, while the groups either side of it have room; otherwise it gives way to the wider group.
    static func frames(
        width: CGFloat, room: CGFloat, leading: CGFloat, trailing: CGFloat, fieldWidest: CGFloat
    ) -> (leading: CGFloat, field: ClosedRange<CGFloat>, trailing: CGFloat) {
        let inset = leadingInset(room: room)
        let available = width - 2 * Spacing.barGroup - Spacing.barEnd
        let leadingLeast = inset + leading
        let field = min(max(available - leadingLeast - trailing, PartSize.barFieldMinimum), fieldWidest)
        let rest = available - field
        var leadingSide = rest / 2
        if leadingSide < leadingLeast {
            leadingSide = leadingLeast
        } else if rest - leadingSide < trailing {
            leadingSide = rest - trailing
        }
        let fieldStart = leadingSide + Spacing.barGroup
        return (inset, fieldStart...(fieldStart + field), width - Spacing.barEnd - trailing)
    }
}

/// Lays out the bar's three groups: the way round the app after the window's buttons, the field, and the commands.
private struct BarLayout: Layout {
    let room: CGFloat
    let fieldWidest: CGFloat
    let height: CGFloat
    let fieldHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let widths = subviews.map { $0.sizeThatFits(.unspecified).width }
        let least =
            BarRowRule.leadingInset(room: room) + (widths.first ?? 0) + PartSize.barFieldMinimum + (widths.last ?? 0)
            + 2 * Spacing.barGroup
            + Spacing.barEnd
        return CGSize(width: proposal.width ?? least, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let leading = subviews[0].sizeThatFits(.unspecified)
        let trailing = subviews[2].sizeThatFits(.unspecified)
        let frames = BarRowRule.frames(
            width: bounds.width, room: room, leading: leading.width, trailing: trailing.width,
            fieldWidest: fieldWidest)
        subviews[0].place(
            at: CGPoint(x: bounds.minX + frames.leading, y: bounds.midY), anchor: .leading,
            proposal: ProposedViewSize(leading))
        let fieldWidth = frames.field.upperBound - frames.field.lowerBound
        subviews[1].place(
            at: CGPoint(x: bounds.minX + frames.field.lowerBound, y: bounds.midY), anchor: .leading,
            proposal: ProposedViewSize(width: fieldWidth, height: fieldHeight))
        subviews[2].place(
            at: CGPoint(x: bounds.minX + frames.trailing, y: bounds.midY), anchor: .leading,
            proposal: ProposedViewSize(trailing))
    }
}

#if DEBUG
struct BarGallery: View {
    private enum Sample: Hashable, CaseIterable {
        case home, items, views, collections

        var name: Text {
            switch self {
            case .home: Text(Words.home)
            case .items: Text(Words.items)
            case .views: Text(Words.views)
            case .collections: Text(Words.collections)
            }
        }
    }

    var body: some View {
        VStack(spacing: Spacing.step16) {
            bar(tint: .sky, current: .items, status: nil)
            bar(tint: .system, current: .home, status: .working)
            bar(tint: .navy, current: .views, status: .warning, needsAttention: true)
            bar(tint: .sand, current: nil, status: nil, isInYourMarfa: true)
            bar(tint: .sky, current: .collections, status: .warning).frame(width: 820)
            HStack(spacing: Spacing.step16) {
                BarSearchToggle(open: nothing)
            }
            .padding(Spacing.step16)
            .background(DesignColor.sheet)
        }
        .frame(width: 1240)
    }

    private func bar(
        tint: WindowTint, current: Sample?, status: BarStatus?, needsAttention: Bool = false,
        isInYourMarfa: Bool = false
    ) -> some View {
        BarRow {
            HStack(spacing: 0) {
                IconButton(.back, .back, iconSize: IconSize.barNavigation, action: nothing)
                IconButton(.forward, .forward, iconSize: IconSize.barNavigation, action: nothing)
                    .disabled(true)
            }
        } places: {
            BarPlaces(
                Text(Words.items), places: Sample.allCases, current: current, name: \.name,
                isAvailable: { $0 != .views || current == .views }, choose: { _ in })
        } foldedPlaces: {
            BarPlaceMenu(
                Text(Words.items), places: Sample.allCases, current: current,
                currentName: current?.name ?? Text(Words.yourMarfa), name: \.name, choose: { _ in })
        } field: {
            BarSearchField(open: nothing)
        } trailing: {
            BarStatusButton(status, name: Text(Words.cantConnect), isShown: .constant(false)) { EmptyView() }
            IconMenu(.display, .display) { Text(Words.list) }.disabled(isInYourMarfa)
            CommandButton(isSmall: false, minimumWidth: 0, action: nothing) {
                Label(Words.new, symbol: .plus)
            }
            MarfaMarkButton(isCurrent: isInYourMarfa, needsAttention: needsAttention, action: nothing)
        }
        .background(tint.deskColor)
        .environment(\.windowTint, tint)
    }
}

#Preview("Light") {
    BarGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    BarGallery().preferredColorScheme(.dark)
}
#endif
