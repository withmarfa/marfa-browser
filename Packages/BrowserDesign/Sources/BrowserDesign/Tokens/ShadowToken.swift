import SwiftUI

/// A floating part's shadow: a hairline ring at its edge and one soft shadow under it.
///
/// Controls have no shadow. The system draws the shadows of windows, sheets, alerts and its own menus, so the tokens
/// here are for the parts the app draws itself.
public struct ShadowToken: Sendable, Equatable {
    /// How strong the ring and the shadow are in one color scheme.
    public struct Strength: Sendable, Equatable {
        /// The opacity of the ring, which is black in light and white in dark unless `ringIsAlwaysBlack` is set.
        public var ring: Double
        /// The opacity of the shadow, which is always black.
        public var shadow: Double
    }

    /// How far the shadow falls below the part.
    public var offset: CGFloat
    /// The shadow's blur as the design gives it, which is twice SwiftUI's shadow radius.
    public var blur: CGFloat
    /// The strength in light.
    public var light: Strength
    /// The strength in dark.
    public var dark: Strength
    /// Whether the ring stays black in dark.
    public var ringIsAlwaysBlack = false

    /// The panel and popovers.
    public static let float = ShadowToken(
        offset: 16, blur: 40, light: Strength(ring: 0.18, shadow: 0.18), dark: Strength(ring: 0.18, shadow: 0.5))
    /// A menu the app draws itself.
    public static let menu = ShadowToken(
        offset: 10, blur: 30, light: Strength(ring: 0.2, shadow: 0.2), dark: Strength(ring: 0.2, shadow: 0.5))
    /// The bottom bar.
    public static let bar = ShadowToken(
        offset: 8, blur: 28, light: Strength(ring: 0.16, shadow: 0.16), dark: Strength(ring: 0.18, shadow: 0.5))
    /// A section of Home while it is dragged.
    public static let lift = ShadowToken(
        offset: 18, blur: 44, light: Strength(ring: 0.18, shadow: 0.22), dark: Strength(ring: 0.18, shadow: 0.5))
    /// A tip the app draws itself.
    public static let tip = ShadowToken(
        offset: 4, blur: 14, light: Strength(ring: 0.2, shadow: 0.12), dark: Strength(ring: 0.2, shadow: 0.12),
        ringIsAlwaysBlack: true)
    /// A window of its own, where the app draws one inside another view.
    public static let window = ShadowToken(
        offset: 22, blur: 60, light: Strength(ring: 0.22, shadow: 0.24), dark: Strength(ring: 0.2, shadow: 0.6))
    /// A dialog the app draws itself.
    public static let dialog = ShadowToken(
        offset: 24, blur: 60, light: Strength(ring: 0.2, shadow: 0.28), dark: Strength(ring: 0.2, shadow: 0.5))
    /// The palette and Quick Add.
    public static let command = ShadowToken(
        offset: 24, blur: 70, light: Strength(ring: 0.22, shadow: 0.3), dark: Strength(ring: 0.2, shadow: 0.6))

    /// The strength to draw with in a color scheme.
    public func strength(in colorScheme: ColorScheme) -> Strength {
        colorScheme == .dark ? dark : light
    }

    /// The ring's color in a color scheme.
    public func ringColor(in colorScheme: ColorScheme) -> Color {
        let strength = strength(in: colorScheme)
        return colorScheme == .dark && !ringIsAlwaysBlack
            ? Color.white.opacity(strength.ring) : Color.black.opacity(strength.ring)
    }
}

extension View {
    /// Puts this view on a filled shape with one of the design's shadows.
    ///
    /// The shadow is under the shape, not under the view's own content.
    public func surface(
        _ fill: some ShapeStyle, in shape: some InsettableShape, shadow: ShadowToken
    ) -> some View {
        modifier(SurfaceModifier(fill: fill, shape: shape, shadow: shadow))
    }
}

private struct SurfaceModifier<Fill: ShapeStyle, Surface: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let fill: Fill
    let shape: Surface
    let shadow: ShadowToken

    func body(content: Content) -> some View {
        content
            .background {
                shape.fill(fill)
                    .shadow(
                        color: .black.opacity(shadow.strength(in: colorScheme).shadow), radius: shadow.blur / 2,
                        y: shadow.offset)
            }
            .overlay {
                shape.stroke(shadow.ringColor(in: colorScheme), lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
    }
}
