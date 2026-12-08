import AppKit
import SwiftUI

/// The colors a highlight in an item's text can be drawn in, which Settings chooses from: the Mac's own six that match
/// the colors Marfa's highlights name, and the accent.
///
/// A highlight is its color at ``strength``, as ``DesignColor/highlight`` is the Mac's yellow at that strength. Each
/// color is the system's, with its own light and dark value.
public enum HighlightColour: Hashable, Sendable {
    case yellow, blue, green, pink, orange, purple
    /// The app's accent, or any color the person chose for it.
    case accent(NSColor)

    /// The six with a name, in the order Settings lists them.
    public static let named: [HighlightColour] = [.yellow, .blue, .green, .pink, .orange, .purple]

    /// How strongly a highlight is drawn over the page: the alpha of ``DesignColor/highlight``.
    public static let strength: Double = 0.38
    /// How strongly a swatch of the color is drawn, mixed with white, as the design's pop-up draws it.
    public static let swatchStrength: Double = 0.6

    /// The color, which changes with the appearance.
    public var nsColor: NSColor {
        switch self {
        case .yellow: .systemYellow
        case .blue: .systemBlue
        case .green: .systemGreen
        case .pink: .systemPink
        case .orange: .systemOrange
        case .purple: .systemPurple
        case .accent(let color): color
        }
    }

    /// The highlight as a web page draws it in `appearance`: the color at ``strength``, as `#rrggbbaa`, or `nil` when
    /// the color has no sRGB value, such as a pattern.
    public func pageColour(in appearance: NSAppearance.Name) -> String? {
        var hex: String?
        (NSAppearance(named: appearance) ?? NSAppearance.currentDrawing()).performAsCurrentDrawingAppearance {
            guard let rgb = nsColor.usingColorSpace(.sRGB) else { return }
            hex = Self.hex(rgb.redComponent, rgb.greenComponent, rgb.blueComponent, Self.strength)
        }
        return hex
    }

    /// A round swatch of the color, `size` across, that draws itself again in each appearance, for a menu item.
    public func swatch(size: CGFloat) -> NSImage {
        let color = nsColor
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let fill = color.blended(withFraction: 1 - Self.swatchStrength, of: .white) ?? color
            fill.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
        image.isTemplate = false
        return image
    }

    static func hex(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat) -> String {
        func byte(_ component: CGFloat) -> Int { Int((min(max(component, 0), 1) * 255).rounded()) }
        return String(format: "#%02x%02x%02x%02x", byte(red), byte(green), byte(blue), byte(alpha))
    }
}
