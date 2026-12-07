import SwiftUI

/// The window's tint: the color of the desk, which is the bar and the space around the page.
///
/// The page is never tinted. The accent color is a separate choice.
public enum WindowTint: Hashable, Sendable, Codable {
    /// The Mac's own gray.
    case system
    case sky
    case navy
    case sand
    case sage
    case rose
    /// A color of the person's own, the same in light and dark.
    case custom(RGB)

    /// The tints the design names, in the order Settings shows them.
    public static let presets: [WindowTint] = [.system, .sky, .navy, .sand, .sage, .rose]

    /// The tint's name, or `nil` for a color of the person's own.
    public var name: Words? {
        switch self {
        case .system: .tintSystem
        case .sky: .tintSky
        case .navy: .tintNavy
        case .sand: .tintSand
        case .sage: .tintSage
        case .rose: .tintRose
        case .custom: nil
        }
    }

    /// A color as sRGB components from 0 to 1.
    public struct RGB: Hashable, Sendable, Codable {
        public var red: Double
        public var green: Double
        public var blue: Double

        public init(red: Double, green: Double, blue: Double) {
            self.red = red
            self.green = green
            self.blue = blue
        }

        /// The color's relative luminance, from 0 for black to 1 for white.
        public var luminance: Double {
            func linear(_ component: Double) -> Double {
                component <= 0.03928 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        }

        /// Whether white words read better on the color than the design's dark text does.
        public var isDeep: Bool {
            let white = 1.05 / (luminance + 0.05)
            let dark = (luminance + 0.05) / (RGB.darkText.luminance + 0.05)
            return white > dark
        }

        var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }

        private static let darkText = RGB(red: 0x1D / 255, green: 0x1D / 255, blue: 0x1F / 255)
    }

    /// The desk's color.
    ///
    /// The system's tint is the Mac's own window background. Sky is the design's desk color, as its frames draw it.
    public var deskColor: Color {
        switch self {
        case .system: Color(nsColor: .windowBackgroundColor)
        case .sky: DesignColor.desk
        case .navy: ColorAsset.tintNavy.color
        case .sand: ColorAsset.tintSand.color
        case .sage: ColorAsset.tintSage.color
        case .rose: ColorAsset.tintRose.color
        case .custom(let rgb): rgb.color
        }
    }

    /// The tint's swatch in Settings, or `nil` for the system's, which is drawn as a split between two grays.
    ///
    /// A swatch is stronger than the desk color it stands for, so that it reads at 18 points.
    public var swatchColor: Color? {
        switch self {
        case .system: nil
        case .sky: RGB(red: 0xA9 / 255, green: 0xC6 / 255, blue: 0xF0 / 255).color
        case .navy: RGB(red: 0x22 / 255, green: 0x39 / 255, blue: 0x5D / 255).color
        case .sand: RGB(red: 0xDC / 255, green: 0xCD / 255, blue: 0xAE / 255).color
        case .sage: RGB(red: 0xA9 / 255, green: 0xCB / 255, blue: 0xAE / 255).color
        case .rose: RGB(red: 0xE6 / 255, green: 0xB4 / 255, blue: 0xBA / 255).color
        case .custom(let rgb): rgb.color
        }
    }

    /// The color scheme the bar on the desk draws its words in, when it is not the window's own.
    ///
    /// Navy in light is deep enough that the bar's words turn white. A color of the person's own turns them white
    /// when it is deep and dark when it is pale, in either scheme, because the color does not change with the scheme.
    public func barColorScheme(in colorScheme: ColorScheme) -> ColorScheme? {
        switch self {
        case .navy: colorScheme == .light ? .dark : nil
        case .custom(let rgb):
            switch (rgb.isDeep, colorScheme) {
            case (true, .light): .dark
            case (false, .dark): .light
            default: nil
            }
        default: nil
        }
    }
}

/// How the floating parts are drawn: the bottom bar, the panel and the menus the app draws itself.
///
/// The bar and the sheets stay solid in both.
public enum InterfaceStyle: String, CaseIterable, Sendable, Codable {
    /// Floating parts are solid.
    case classic
    /// Floating parts are Liquid Glass, and let the page show through.
    case glass

    /// The style's name.
    public var name: Words {
        switch self {
        case .classic: .classic
        case .glass: .glass
        }
    }
}

extension EnvironmentValues {
    /// The window's tint, which Settings sets.
    @Entry public var windowTint: WindowTint = .sky
    /// How the floating parts are drawn, which Settings sets.
    @Entry public var interfaceStyle: InterfaceStyle = .classic
    /// Stands in for the system's Reduce Transparency setting.
    ///
    /// SwiftUI's environment cannot set that setting. Only a render of a part sets this; in the app it is `nil` and
    /// the system's setting rules.
    @Entry public var reduceTransparencyOverride: Bool?
}

/// What a floating part is made of: solid, or Liquid Glass.
public enum FloatingGround: Sendable, Equatable {
    case solid
    case glass

    /// Glass only when the interface style asks for it and Reduce Transparency is off.
    public static func resolve(style: InterfaceStyle, reduceTransparency: Bool) -> FloatingGround {
        style == .glass && !reduceTransparency ? .glass : .solid
    }
}

/// How the window's toolbar is drawn over the desk.
public struct ToolbarGround: Sendable, Equatable {
    /// Whether the toolbar's own background shows.
    public var visibility: Visibility
    /// The scheme for the toolbar's words, or `nil` for the window's.
    public var colorScheme: ColorScheme?

    /// The toolbar for a tint.
    ///
    /// The toolbar keeps the tint. A deep tint shows its background so that the words can turn white. With Reduce
    /// Transparency the background is shown and opaque, so the glass of the toolbar and the scroll edge effect
    /// lie on the desk's color and not on the page. Increase Contrast changes nothing here: the system's own
    /// edges apply, and the design's colors have values of their own for it.
    public static func resolve(tint: WindowTint, colorScheme: ColorScheme, reduceTransparency: Bool) -> ToolbarGround {
        let barScheme = tint.barColorScheme(in: colorScheme)
        return ToolbarGround(
            visibility: barScheme != nil || reduceTransparency ? .visible : .automatic, colorScheme: barScheme)
    }
}

extension View {
    /// Draws this view on one of the design's floating surfaces: solid with a shadow, or Liquid Glass, as
    /// the `interfaceStyle` environment value says.
    ///
    /// With a window tint other than the system's or Sky, the glass takes some of the desk's color.
    public func floatingSurface(in shape: some InsettableShape, shadow: ShadowToken) -> some View {
        modifier(FloatingSurfaceModifier(shape: shape, shadow: shadow))
    }
}

private struct FloatingSurfaceModifier<Surface: InsettableShape>: ViewModifier {
    @Environment(\.interfaceStyle) private var interfaceStyle
    @Environment(\.windowTint) private var windowTint
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @Environment(\.reduceTransparencyOverride) private var reduceTransparencyOverride
    let shape: Surface
    let shadow: ShadowToken

    func body(content: Content) -> some View {
        switch FloatingGround.resolve(
            style: interfaceStyle, reduceTransparency: reduceTransparencyOverride ?? systemReduceTransparency)
        {
        case .solid:
            content.surface(DesignColor.panel, in: shape, shadow: shadow)
        case .glass:
            content.glassEffect(glass, in: shape)
        }
    }

    private var glass: Glass {
        switch windowTint {
        case .system, .sky: .regular
        default: .regular.tint(windowTint.deskColor.opacity(0.55))
        }
    }
}
