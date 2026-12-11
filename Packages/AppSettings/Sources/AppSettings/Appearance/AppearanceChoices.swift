import AppKit
import BrowserCore
import BrowserDesign
import SwiftUI

// BrowserCore keeps plain values and cannot see the design, so the settings package, which sees both, turns each
// choice into what the design draws.

extension ColourValue {
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }

    init(_ color: NSColor) {
        let rgb = color.usingColorSpace(.sRGB) ?? color
        self.init(red: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent)
    }

    var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: 1) }
}

extension TintChoice {
    var windowTint: WindowTint {
        switch self {
        case .system: .system
        case .sky: .sky
        case .navy: .navy
        case .sand: .sand
        case .sage: .sage
        case .rose: .rose
        case .custom(let value): .custom(.init(red: value.red, green: value.green, blue: value.blue))
        }
    }

    /// The name VoiceOver and the tip give, and the row's second line shows.
    var name: String {
        switch self {
        case .system: Words.tintSystemTip.string
        case .sky: DesignWords.tintSky.string
        case .navy: DesignWords.tintNavy.string
        case .sand: DesignWords.tintSand.string
        case .sage: DesignWords.tintSage.string
        case .rose: DesignWords.tintRose.string
        case .custom: Words.yourOwnColour.string
        }
    }

    /// The row's second line: the name without its explanation.
    var summary: String {
        self == .system ? DesignWords.tintSystem.string : name
    }
}

extension AccentChoice {
    /// The accent the app draws with, or `nil` to follow the Mac's.
    var color: Color? {
        switch self {
        case .system: nil
        case .purple: .purple
        case .pink: .pink
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .graphite: Color(nsColor: .systemGray)
        case .custom(let value): value.color
        }
    }

    var name: String {
        switch self {
        case .system: Words.accentSystem.string
        case .purple: Words.accentPurple.string
        case .pink: Words.accentPink.string
        case .red: Words.accentRed.string
        case .orange: Words.accentOrange.string
        case .yellow: Words.accentYellow.string
        case .green: Words.accentGreen.string
        case .graphite: Words.accentGraphite.string
        case .custom: Words.yourOwnColour.string
        }
    }
}

extension HighlightChoice {
    /// The color a highlight is drawn in, given the app's accent.
    func colour(accent: AccentChoice) -> HighlightColour {
        switch self {
        case .yellow: .yellow
        case .blue: .blue
        case .green: .green
        case .pink: .pink
        case .orange: .orange
        case .purple: .purple
        case .accent: .accent(accent.nsColor)
        }
    }

    var title: String {
        switch self {
        case .yellow: Words.accentYellow.string
        case .blue: Words.highlightBlue.string
        case .green: Words.accentGreen.string
        case .pink: Words.accentPink.string
        case .orange: Words.accentOrange.string
        case .purple: Words.accentPurple.string
        case .accent: Words.highlightAccent.string
        }
    }
}

extension MenuStyleChoice {
    /// What the choice makes of every menu, the context menus' and the menu bar's.
    public var menuIcons: MenuIcons {
        switch self {
        case .withIcons: .shown
        case .mac: .system
        }
    }

    var title: String {
        switch self {
        case .withIcons: Words.menuStyleWithIcons.string
        case .mac: Words.accentSystem.string
        }
    }

    /// The row's second line, which says what the choice does.
    var note: String {
        switch self {
        case .withIcons: Words.menuStyleWithIconsNote.string
        case .mac: Words.menuStyleMacNote.string
        }
    }
}

extension WebPictureLoading {
    var title: String {
        switch self {
        case .ask: Words.ask.string
        case .always: Words.always.string
        case .never: Words.never.string
        }
    }
}

extension InterfaceStyleChoice {
    var style: InterfaceStyle {
        switch self {
        case .classic: .classic
        case .glass: .glass
        }
    }

    var title: String { style.name.string }
}

extension ToolbarStyleChoice {
    var windowBar: WindowBar {
        switch self {
        case .standard: .standard
        case .native: .native
        }
    }

    var title: String {
        switch self {
        case .standard: Words.standard.string
        case .native: Words.toolbarNative.string
        }
    }
}

extension TypeIconChoice {
    var style: TypeIconStyle {
        switch self {
        case .colour: .color
        case .grey: .gray
        }
    }

    var title: String {
        switch self {
        case .colour: DesignWords.colour.string
        case .grey: Words.iconsGrey.string
        }
    }
}

extension AppTheme {
    /// The color scheme this theme forces, or `nil` to follow the system.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

extension StartingPlace {
    var title: String {
        switch self {
        case .home: DesignWords.home.string
        case .whereYouLeftOff: Words.whereYouLeftOff.string
        case .items: DesignWords.items.string
        }
    }
}

/// Applies the person's appearance choices to a scene: the color scheme, the window tint, the interface style, the main
/// window's bar, the type icons, the menu style, the interface's text size and the accent.
private struct AppAppearance: ViewModifier {
    let preferences: AppPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let motion = Motion.animation(reduceMotion: reduceMotion)
        content
            .environment(\.windowTint, preferences.windowTint.windowTint)
            .environment(\.interfaceStyle, preferences.interfaceStyle.style)
            .environment(\.windowBar, preferences.toolbarStyle.windowBar)
            .environment(\.typeIconStyle, preferences.typeIconStyle.style)
            .environment(\.menuIcons, preferences.menuStyle.menuIcons)
            .interfaceTextSize(CGFloat(preferences.interfaceTextSize))
            .appAccent(preferences.accent.color)
            .animation(motion, value: preferences.windowTint)
            .animation(motion, value: preferences.accent)
            .animation(motion, value: preferences.interfaceStyle)
            .preferredColorScheme(preferences.theme.colorScheme)
            .animation(motion, value: preferences.theme)
    }
}

extension View {
    /// Draws this scene as the person's appearance choices say.
    ///
    /// A change of scheme, tint or accent fades over ``Motion/duration``, and happens at once with Reduce Motion on.
    public func appearance(of preferences: AppPreferences) -> some View {
        modifier(AppAppearance(preferences: preferences))
    }
}
