import SwiftUI

/// The motion of the window: how a floating part, a bar or a row comes and goes.
///
/// A part rises or slides 8 points and fades in, over 0.2 seconds on one curve, and leaves the same way, while the
/// layout around it moves on the same curve. A part used all day, such as the palette or Quick Add, only fades, over
/// 0.12 seconds. With Reduce Motion on, the part and the layout change at once. Hover, selection and tab changes have
/// no motion.
public enum Motion {
    /// How long a part takes to come or go.
    public static let duration: TimeInterval = 0.2
    /// How far a part moves as it comes or goes.
    public static let distance: CGFloat = Spacing.step8
    /// The curve every part comes and goes on.
    public static let animation: Animation = .easeInOut(duration: duration)

    /// The curve for a change, or none with Reduce Motion on, so the layout changes at once.
    public static func animation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : animation
    }

    /// How long a button shows that it did its work, such as Copied after Copy, before it reads as it did.
    public static let doneHold: Duration = .seconds(2)

    /// How long a part used all day, such as the palette or Quick Add, takes to fade in or out, with no movement.
    public static let fadeDuration: TimeInterval = 0.12

    /// How long a button shows that it worked, such as Copy showing Copied, before it shows its own words again.
    public static let confirmationHold: Duration = .seconds(2)

    /// The fade of a part used all day, or none with Reduce Motion on, so it comes and goes at once.
    public static func fade(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: fadeDuration)
    }

    /// Where a part is drawn while it is away: `distance` toward the edge it comes from.
    public static func offset(from edge: Edge) -> CGSize {
        switch edge {
        case .top: CGSize(width: 0, height: -distance)
        case .bottom: CGSize(width: 0, height: distance)
        case .leading: CGSize(width: -distance, height: 0)
        case .trailing: CGSize(width: distance, height: 0)
        }
    }
}

/// A part that comes from an edge: it moves ``Motion/distance`` and fades.
public struct MotionTransition: Transition {
    let edge: Edge

    public func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .offset(phase.isIdentity ? .zero : Motion.offset(from: edge))
    }
}

extension Transition where Self == MotionTransition {
    /// The window's motion for a part that comes from `edge`.
    ///
    /// Animate the change that shows the part with `motion(value:)` on the container whose layout it moves.
    public static func motion(from edge: Edge) -> MotionTransition { MotionTransition(edge: edge) }
}

extension View {
    /// Animates the parts that come and go inside this view, and the layout they move, whenever `value` changes.
    ///
    /// Put it on the container whose layout the part moves, so nothing around the part jumps.
    public func motion(value: some Equatable) -> some View {
        modifier(MotionAnimation(value: value))
    }
}

private struct MotionAnimation<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let value: Value

    func body(content: Content) -> some View {
        content.animation(Motion.animation(reduceMotion: reduceMotion), value: value)
    }
}
