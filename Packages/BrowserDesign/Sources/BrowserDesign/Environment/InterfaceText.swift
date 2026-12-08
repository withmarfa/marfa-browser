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

/// A view's height at the interface's text size, read from the environment: fixed, at least or at most.
private struct ScaledHeight: ViewModifier {
    enum Bound { case exactly, atLeast, atMost }

    let points: CGFloat
    let bound: Bound
    let alignment: Alignment
    @Environment(\.interfaceTextSize) private var textSize

    func body(content: Content) -> some View {
        let height = TextScale.points(points, textSize: textSize)
        content.frame(
            minHeight: bound == .atMost ? nil : height, maxHeight: bound == .atLeast ? nil : height,
            alignment: alignment)
    }
}

/// A view's width at the interface's text size, read from the environment.
private struct ScaledWidth: ViewModifier {
    let points: CGFloat
    let isMinimum: Bool
    let alignment: Alignment
    @Environment(\.interfaceTextSize) private var textSize

    func body(content: Content) -> some View {
        let width = TextScale.points(points, textSize: textSize)
        content.frame(minWidth: width, maxWidth: isMinimum ? nil : width, alignment: alignment)
    }
}

extension View {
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

    /// Sets this view's width to `width` at the base text size, following the interface's text size.
    public func scaledFrame(width: CGFloat, alignment: Alignment = .center) -> some View {
        modifier(ScaledWidth(points: width, isMinimum: false, alignment: alignment))
    }

    /// Makes this view at least `minWidth` wide at the base text size, following the interface's text size.
    public func scaledFrame(minWidth: CGFloat, alignment: Alignment = .center) -> some View {
        modifier(ScaledWidth(points: minWidth, isMinimum: true, alignment: alignment))
    }
}
