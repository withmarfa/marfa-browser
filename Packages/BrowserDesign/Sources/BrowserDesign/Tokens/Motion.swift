import SwiftUI

/// The one motion of the window: how a floating part, a bar or a row comes and goes.
///
/// A part rises or slides 8 points and fades in, over 0.2 seconds on one curve, and leaves the same way. With Reduce
/// Motion on, it only fades. Hover, selection and tab changes have no motion.
public enum Motion {
    /// How long a part takes to come or go.
    public static let duration: TimeInterval = 0.2
    /// How far a part moves as it comes or goes.
    public static let distance: CGFloat = Spacing.step8
    /// The curve every part comes and goes on.
    public static let animation: Animation = .easeInOut(duration: duration)

    /// Where a part is drawn while it is away: `distance` toward the edge it comes from, or where it is with Reduce
    /// Motion on.
    public static func offset(from edge: Edge, reduceMotion: Bool) -> CGSize {
        guard !reduceMotion else { return .zero }
        switch edge {
        case .top: return CGSize(width: 0, height: -distance)
        case .bottom: return CGSize(width: 0, height: distance)
        case .leading: return CGSize(width: -distance, height: 0)
        case .trailing: return CGSize(width: distance, height: 0)
        }
    }
}

/// A part that comes from an edge: it moves ``Motion/distance`` and fades, or only fades with Reduce Motion on.
public struct MotionTransition: Transition {
    let edge: Edge

    public func body(content: Content, phase: TransitionPhase) -> some View {
        content.modifier(MotionPhase(edge: edge, isAway: !phase.isIdentity))
    }
}

extension Transition where Self == MotionTransition {
    /// The window's motion for a part that comes from `edge`.
    ///
    /// Animate the change that shows the part with `motion(value:)`.
    public static func motion(from edge: Edge) -> MotionTransition { MotionTransition(edge: edge) }
}

extension View {
    /// Animates a part that comes and goes inside this view, on the window's one curve, whenever `value` changes.
    public func motion(value: some Equatable) -> some View {
        animation(Motion.animation, value: value)
    }
}

private struct MotionPhase: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let edge: Edge
    let isAway: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isAway ? 0 : 1)
            .offset(isAway ? Motion.offset(from: edge, reduceMotion: reduceMotion) : .zero)
    }
}
