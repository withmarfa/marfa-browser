import SwiftUI

// The window's bar, as the design system's Bar card draws it.

extension Spacing {
    /// Between the bar's three groups: the way round the app, the search field and the commands at its end.
    public static let barGroup: CGFloat = step12
    /// From the bar's last command to the window's trailing edge.
    public static let barEnd: CGFloat = step12
    /// From the zoom button to Back.
    public static let windowButtonsTrail: CGFloat = 14
    /// Before the first place, after Forward.
    public static let placesLead: CGFloat = related
    /// In from the edge of a place's word, and of the search field's icon.
    public static let placeInset: CGFloat = related
    /// Between the places.
    public static let placeGap: CGFloat = tight
    /// In from the edge of the search field.
    public static let fieldInset: CGFloat = step8
    /// The ring of the desk's colour round the attention dot on the Marfa mark, whose outer edge meets the mark's
    /// circle at its top right.
    public static let attentionRing: CGFloat = 2
    /// The accent's glow round a field that has the keyboard, from the field's edge.
    public static let focusGlow: CGFloat = 4
}

/// How faint a control on the bar is when it has nothing to do.
public enum BarFade {
    /// A place, the search field and the mark.
    public static let unavailable = 0.4
}

extension View {
    /// Fades this control on the bar while it is disabled, as the design draws a control with nothing to do.
    ///
    /// The system's own bordered buttons and menus fade themselves, and ``IconButton`` fades itself to
    /// ``ControlFade/iconButton``; a place, the field and the mark use this.
    public func barFade() -> some View {
        modifier(BarFadeModifier())
    }
}

private struct BarFadeModifier: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content.opacity(isEnabled ? 1 : BarFade.unavailable)
    }
}

/// What the bar's raised parts are drawn in on a deep tint, where its words turn white: white, faint enough that the
/// tint shows through, as the design's deep rule draws them.
enum DeepBarInk {
    /// A current place and the search field.
    static let raised = Color.white.opacity(0.16)
    /// The hairline round a current place.
    static let line = Color.white.opacity(0.14)
    /// The hairline round the search field.
    static let lineStrong = Color.white.opacity(0.2)
}

extension EnvironmentValues {
    /// Whether the bar sits on a deep tint, where its words are white and its raised parts translucent white.
    @Entry var barIsOnDeepTint = false
}

extension PartSize {
    /// The room the window's buttons take at the bar's start until the window says: 20 in, three of 12 with 8 between
    /// them, and 14 after.
    public static let windowButtons: CGFloat = 86
    /// The search field's width when the bar has room for it.
    public static let barField: CGFloat = 400
    /// The search field's width in a narrow window, where the places fold into one menu.
    public static let barFieldNarrow: CGFloat = 300
    /// The least width the search field takes.
    public static let barFieldMinimum: CGFloat = 160
    /// The Marfa mark's height on the bar, in its 28 circle.
    public static let barMark: CGFloat = 20
    /// The dot on the mark when something needs the owner.
    public static let attentionDot: CGFloat = 8
    /// The search field in the system's toolbar, open.
    public static let toolbarField: CGFloat = 240
}

extension IconSize {
    /// Back, Forward and the search field's magnifying glass on the bar.
    public static let barNavigation: CGFloat = 14
}
