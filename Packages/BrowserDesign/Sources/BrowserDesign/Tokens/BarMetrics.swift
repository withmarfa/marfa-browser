import CoreGraphics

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
    public static let unavailable = 0.4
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
