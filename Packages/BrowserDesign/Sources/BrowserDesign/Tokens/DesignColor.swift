import AppKit
import SwiftUI

/// The design system's colors.
///
/// Each is a color set in the package's asset catalog with a light and a dark value, so the system switches them.
/// The accent is not here: it is the tint that system controls draw with, which follows the Mac's accent color
/// unless the app sets its own with `appAccent(_:)`. Use ``AccentTintStyle`` and ``AccentTextStyle`` for the two
/// colors the design derives from it.
public enum DesignColor {
    /// The window's ground, behind the sheets and under the bar, which a window tint replaces.
    public static let desk = ColorAsset.desk.color
    /// A page, which holds what a person reads and is never tinted.
    public static let sheet = ColorAsset.sheet.color
    /// Inside a field, the current place on the bar and a tip.
    public static let raised = ColorAsset.raised.color
    /// The panel, popovers and the bottom bar.
    public static let panel = ColorAsset.panel.color

    /// Primary text: names and text.
    public static let text = ColorAsset.text.color
    /// The quiet line: sources, times, counts, labels and group headings.
    public static let textSecondary = ColorAsset.textSecondary.color
    /// Placeholders and what is unavailable, never text a person must read.
    public static let textTertiary = ColorAsset.textTertiary.color

    /// Hairlines, and the edges of sheets, groups and cards.
    public static let line = ColorAsset.line.color
    /// The edge of a control that holds a value: a field or a checkbox.
    public static let lineStrong = ColorAsset.lineStrong.color
    /// Gray controls: buttons, tags, tiers, pop-ups and the word button in the bottom bar.
    public static let controlFill = ColorAsset.controlFill.color
    /// A switch that is off, and a scrubber's track.
    public static let controlFillStrong = ColorAsset.controlFillStrong.color
    /// A row under the pointer.
    public static let hover = ColorAsset.hover.color
    /// What is current: the open row, the current place and a pressed icon button.
    public static let current = ColorAsset.current.color

    /// Text on the accent: the main button.
    public static let onAccent = ColorAsset.onAccent.color
    /// The bin, removing and deleting only.
    public static let destructive = ColorAsset.destructive.color
    /// A destructive icon's circle under the pointer, in the bottom bar.
    public static let destructiveHover = destructive.opacity(0.12)
    /// Something needs the person: the warning button and a clash.
    public static let needsYou = ColorAsset.needsYou.color
    /// Done or working: a status.
    public static let done = ColorAsset.done.color
    /// A favorite's star.
    public static let star = ColorAsset.star.color
    /// The dot on the Marfa mark when something needs the person.
    public static let attention = ColorAsset.attention.color
    /// The Marfa mark in the bar.
    public static let mark = ColorAsset.mark.color
    /// A highlight in an item's text, and the words a search found.
    public static let highlight = ColorAsset.highlight.color
    /// Behind a menu the app draws itself.
    public static let menuBackground = ColorAsset.menuBackground.color
}

/// The color sets in the package's asset catalog, by name.
enum ColorAsset: String, CaseIterable {
    case desk = "Desk"
    case sheet = "Sheet"
    case raised = "Raised"
    case panel = "Panel"
    case text = "Text"
    case textSecondary = "TextSecondary"
    case textTertiary = "TextTertiary"
    case line = "Line"
    case lineStrong = "LineStrong"
    case controlFill = "ControlFill"
    case controlFillStrong = "ControlFillStrong"
    case hover = "Hover"
    case current = "Current"
    case onAccent = "OnAccent"
    case destructive = "Destructive"
    case needsYou = "NeedsYou"
    case done = "Done"
    case star = "Star"
    case attention = "Attention"
    case mark = "Mark"
    case highlight = "Highlight"
    case menuBackground = "MenuBackground"
    case cardMat = "CardMat"
    case cardSheet = "CardSheet"
    case cardSheetEdge = "CardSheetEdge"
    case cardChip = "CardChip"
    case cardRingIdle = "CardRingIdle"
    case dateRed = "DateRed"
    case cardPin = "CardPin"
    case typeGold = "TypeGold"
    case typeClay = "TypeClay"
    case typeLeaf = "TypeLeaf"
    case typeTeal = "TypeTeal"
    case typeSky = "TypeSky"
    case typeViolet = "TypeViolet"
    case typePink = "TypePink"
    case typeSlate = "TypeSlate"
    case tintNavy = "TintNavy"
    case tintSand = "TintSand"
    case tintSage = "TintSage"
    case tintRose = "TintRose"

    var color: Color { Color(rawValue, bundle: .module) }
}

/// The accent at the strength of a selected row, the Feed label and a focus ring's glow.
///
/// It follows the `appAccent` environment value, and the Mac's accent color when the app has none of its own.
public struct AccentTintStyle: ShapeStyle {
    public init() {}

    public func resolve(in environment: EnvironmentValues) -> some ShapeStyle {
        environment.resolvedAccent.opacity(environment.colorScheme == .dark ? 0.22 : 0.12)
    }
}

/// The accent as text: on ``AccentTintStyle``, a notice's action and a link.
///
/// It is the accent, darkened in light and lightened in dark so that it reads as text.
public struct AccentTextStyle: ShapeStyle {
    public init() {}

    public func resolve(in environment: EnvironmentValues) -> some ShapeStyle {
        let accent = environment.resolvedAccent
        return environment.colorScheme == .dark
            ? accent.mix(with: .white, by: 0.29) : accent.mix(with: .black, by: 0.25)
    }
}

extension ShapeStyle where Self == AccentTintStyle {
    /// The accent at the strength of a selected row.
    public static var accentTint: AccentTintStyle { AccentTintStyle() }
}

/// How a selected row is filled: the accent tint while its list has the keyboard in the front window, and
/// ``DesignColor/current`` otherwise, as Finder and Mail draw an unfocused selection in gray.
///
/// It follows the `selectionIsActive` environment value.
public struct SelectionFillStyle: ShapeStyle {
    public init() {}

    public func resolve(in environment: EnvironmentValues) -> some ShapeStyle {
        environment.selectionIsActive
            ? AnyShapeStyle(AccentTintStyle()) : AnyShapeStyle(DesignColor.current)
    }
}

extension ShapeStyle where Self == SelectionFillStyle {
    /// The fill of a selected row.
    public static var selectionFill: SelectionFillStyle { SelectionFillStyle() }
}

extension EnvironmentValues {
    /// Whether the list a selection is in has the keyboard in the key window.
    ///
    /// The selection is drawn in the accent only then. Set it where a list is drawn; it is `true` where nothing sets it.
    @Entry public var selectionIsActive: Bool = true
}

extension ShapeStyle where Self == AccentTextStyle {
    /// The accent as text.
    public static var accentText: AccentTextStyle { AccentTextStyle() }
}

/// The accent itself, as the app draws it: the app's own accent, or the Mac's when the app has none.
///
/// It follows the `appAccent` environment value, as ``AccentTintStyle`` does, without the tint's opacity.
public struct AccentStyle: ShapeStyle {
    public init() {}

    public func resolve(in environment: EnvironmentValues) -> some ShapeStyle {
        environment.resolvedAccent
    }
}

extension ShapeStyle where Self == AccentStyle {
    /// The app's accent, for a word or a mark that takes the accent.
    public static var accent: AccentStyle { AccentStyle() }
}

extension EnvironmentValues {
    /// The app's own accent color, or `nil` to follow the Mac's.
    ///
    /// Set it with the `appAccent(_:)` modifier, which also sets the tint that system controls draw with.
    @Entry public var appAccent: Color?

    var resolvedAccent: Color { appAccent ?? .accentColor }
}

extension View {
    /// Sets the app's own accent color for this view and the views in it, or follows the Mac's when `nil`.
    ///
    /// System controls take it as their tint, and ``AccentTintStyle`` and ``AccentTextStyle`` follow it.
    public func appAccent(_ color: Color?) -> some View {
        tint(color).environment(\.appAccent, color)
    }
}

/// The colors of the words of a part that the app draws in a web page, such as an item's heading above its text.
public enum PageWordColor: Sendable, CaseIterable {
    /// ``DesignColor/text``.
    case text
    /// ``DesignColor/textSecondary``.
    case secondary
    /// ``DesignColor/textTertiary``, as a placeholder is drawn.
    case tertiary

    private var asset: ColorAsset {
        switch self {
        case .text: .text
        case .secondary: .textSecondary
        case .tertiary: .textTertiary
        }
    }

    /// The color as a web page draws it in `appearance`, as `#rrggbbaa`, so the page takes the token's own value.
    public func pageColour(in appearance: NSAppearance.Name) -> String? {
        guard let color = NSColor(named: asset.rawValue, bundle: DesignResources.bundle) else { return nil }
        var hex: String?
        (NSAppearance(named: appearance) ?? NSAppearance.currentDrawing()).performAsCurrentDrawingAppearance {
            guard let rgb = color.usingColorSpace(.sRGB) else { return }
            hex = HighlightColour.hex(rgb.redComponent, rgb.greenComponent, rgb.blueComponent, rgb.alphaComponent)
        }
        return hex
    }
}
