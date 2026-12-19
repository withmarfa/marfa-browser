import SwiftUI

extension EnvironmentValues {
    /// The size of the interface's body text in points, which Settings sets.
    ///
    /// Every text style but ``TextStyle/reading`` follows it in proportion to ``TextStyle/baseSize``, and so do the
    /// heights that hold a line of text (``TextScale``). An item's text has its own size in the Editor settings.
    @Entry public var interfaceTextSize: CGFloat = TextStyle.baseSize
}

extension View {
    /// Sets the interface's text to `size` points for this view and the views in it: the text styles, the heights that
    /// hold a line of text, and the font of text that sets none.
    ///
    /// At ``TextStyle/baseSize`` it sets no font, so the system's controls keep their own.
    public func interfaceTextSize(_ size: CGFloat) -> some View {
        environment(\.interfaceTextSize, size)
            .font(size == TextStyle.baseSize ? nil : TextStyle.body.font(textSize: size))
    }
}

/// How a height or a width that holds text follows the interface's text size.
///
/// A row, a field or a bar grows and shrinks with its text, so a larger size never clips a line and a smaller one
/// makes the rows denser.
public enum TextScale {
    /// `points` at the text size, in proportion to ``TextStyle/baseSize``, rounded to a whole point.
    public static func points(_ points: CGFloat, textSize: CGFloat) -> CGFloat {
        guard textSize != TextStyle.baseSize else { return points }
        return (points * textSize / TextStyle.baseSize).rounded()
    }
}

/// Whether a scaled size is exact, a least or a most.
private enum ScaleBound { case exactly, atLeast, atMost }

/// A view's height at the interface's text size, read from the environment: fixed, at least or at most.
private struct ScaledHeight: ViewModifier {
    let points: CGFloat
    let bound: ScaleBound
    let alignment: Alignment
    @Environment(\.interfaceTextSize) private var textSize

    func body(content: Content) -> some View {
        let height = TextScale.points(points, textSize: textSize)
        content.frame(
            minHeight: bound == .atMost ? nil : height, maxHeight: bound == .atLeast ? nil : height,
            alignment: alignment)
    }
}

/// A view's width at the interface's text size, read from the environment: fixed, at least or at most.
private struct ScaledWidth: ViewModifier {
    let points: CGFloat
    let bound: ScaleBound
    let alignment: Alignment
    @Environment(\.interfaceTextSize) private var textSize

    func body(content: Content) -> some View {
        let width = TextScale.points(points, textSize: textSize)
        content.frame(
            minWidth: bound == .atMost ? nil : width, maxWidth: bound == .atLeast ? nil : width, alignment: alignment)
    }
}

/// The words of a system control, at the interface's text size.
private struct ControlFont: ViewModifier {
    let isSmall: Bool
    @Environment(\.interfaceTextSize) private var textSize

    func body(content: Content) -> some View {
        if textSize == TextStyle.baseSize {
            content
        } else {
            content.font(.system(size: TextScale.points(isSmall ? 11 : TextStyle.baseSize, textSize: textSize)))
        }
    }
}

/// The size of a system control at the interface's text size.
private struct InterfaceControlSize: ViewModifier {
    let isSmall: Bool
    @Environment(\.interfaceTextSize) private var textSize

    func body(content: Content) -> some View {
        if isSmall {
            content.controlSize(ControlSize(textSize: TextScale.points(11, textSize: textSize)))
        } else if textSize == TextStyle.baseSize {
            content
        } else {
            content.controlSize(ControlSize(textSize: textSize))
        }
    }
}

extension ControlSize {
    /// The system's control size whose words are nearest the interface's text size: small at 11 points, regular at 12 to
    /// 14, large at 15 to 19 and extra large from 20.
    public init(textSize: CGFloat) {
        switch textSize {
        case ..<12: self = .small
        case ..<15: self = .regular
        case ..<20: self = .large
        default: self = .extraLarge
        }
    }
}

extension View {
    /// Gives the system's controls in this view the control size that matches the interface's text size.
    ///
    /// A pop-up, a switch or a field then grows with the words in it. At the base text size it sets none, so the
    /// controls keep the system's, unless they are small.
    ///
    /// - Parameter isSmall: Whether the controls are the small size, whose words are 11 points at the base size.
    public func interfaceControlSize(isSmall: Bool = false) -> some View {
        modifier(InterfaceControlSize(isSmall: isSmall))
    }

    /// Draws the words and icon inside a system control's label at the interface's text size.
    ///
    /// The system draws a bordered button or a menu button from its control size and ignores the font the
    /// environment sets, but it sizes the control to a label that sets a font of its own. At the base text size it sets
    /// none, so the control keeps the system's.
    ///
    /// - Parameter isSmall: Whether the control is the small size, whose words are 11 points at the base size.
    public func controlFont(isSmall: Bool = false) -> some View {
        modifier(ControlFont(isSmall: isSmall))
    }

    /// Sets this view's height to `height` at the base text size, following the interface's text size.
    public func scaledFrame(height: CGFloat, alignment: Alignment = .center) -> some View {
        modifier(ScaledHeight(points: height, bound: .exactly, alignment: alignment))
    }

    /// Makes this view at least `minHeight` high at the base text size, following the interface's text size.
    public func scaledFrame(minHeight: CGFloat, alignment: Alignment = .center) -> some View {
        modifier(ScaledHeight(points: minHeight, bound: .atLeast, alignment: alignment))
    }

    /// Makes this view at most `maxHeight` high at the base text size, following the interface's text size.
    public func scaledFrame(maxHeight: CGFloat, alignment: Alignment = .center) -> some View {
        modifier(ScaledHeight(points: maxHeight, bound: .atMost, alignment: alignment))
    }

    /// Sets this view's width and height to `width` and `height` at the base text size, following the interface's text
    /// size.
    public func scaledFrame(width: CGFloat, height: CGFloat, alignment: Alignment = .center) -> some View {
        scaledFrame(width: width, alignment: alignment).scaledFrame(height: height, alignment: alignment)
    }

    /// Sets this view's width to `width` at the base text size, following the interface's text size.
    public func scaledFrame(width: CGFloat, alignment: Alignment = .center) -> some View {
        modifier(ScaledWidth(points: width, bound: .exactly, alignment: alignment))
    }

    /// Makes this view at least `minWidth` wide at the base text size, following the interface's text size.
    public func scaledFrame(minWidth: CGFloat, alignment: Alignment = .center) -> some View {
        modifier(ScaledWidth(points: minWidth, bound: .atLeast, alignment: alignment))
    }

    /// Makes this view at most `maxWidth` wide at the base text size, following the interface's text size.
    public func scaledFrame(maxWidth: CGFloat, alignment: Alignment = .center) -> some View {
        modifier(ScaledWidth(points: maxWidth, bound: .atMost, alignment: alignment))
    }
}
