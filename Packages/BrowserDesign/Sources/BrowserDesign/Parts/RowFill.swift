import SwiftUI

/// The measures of a list row.
public enum RowSize: Sendable {
    case list

    /// How far the row's content sits in from each end.
    public var edge: CGFloat { Spacing.step12 }

    /// The space between the row's leading mark, its name and what follows.
    public var spacing: CGFloat { Spacing.related }

    /// The row's corner radius.
    public var radius: CGFloat { Radius.row }
}

/// How a row is filled, because a row's state is a fill and never a line.
///
/// Every row draws its state with `rowFill(_:isHovered:radius:)`, so all rows fill alike.
public enum RowHighlight: Sendable {
    case none
    /// The open row, or the current place.
    case current
    /// One of the selected rows.
    case selected

    /// The fill a row in this state takes, with the pointer over it or not.
    ///
    /// A selected row is the accent tint, or the current fill while its list does not have the keyboard in the key
    /// window (``SelectionFillStyle``). The pointer changes only a row with no other state.
    func fill(isHovered: Bool) -> RowFill {
        switch self {
        case .selected: .selection
        case .current: .current
        case .none: isHovered ? .hover : .clear
        }
    }
}

/// The fills a row's state is drawn in.
enum RowFill: Sendable, Equatable {
    case clear, hover, selection, current

    var style: AnyShapeStyle {
        switch self {
        case .clear: AnyShapeStyle(.clear)
        case .hover: AnyShapeStyle(DesignColor.hover)
        case .selection: AnyShapeStyle(.selectionFill)
        case .current: AnyShapeStyle(DesignColor.current)
        }
    }
}

extension View {
    /// Fills this row for its state, in a rounded rectangle of `radius`, and lets the whole shape take clicks.
    ///
    /// - Parameters:
    ///   - highlight: Whether the row is selected, current or neither.
    ///   - isHovered: Whether the pointer is over the row.
    ///   - radius: The row's corner radius, such as ``RowSize/radius``.
    public func rowFill(_ highlight: RowHighlight, isHovered: Bool, radius: CGFloat) -> some View {
        background(highlight.fill(isHovered: isHovered).style, in: .rect(cornerRadius: radius))
            .contentShape(.rect(cornerRadius: radius))
    }

    /// Rings the row the keyboard is on in a list that has the keyboard, in the tint at half strength.
    ///
    /// - Parameters:
    ///   - isShown: Whether the row has the keyboard.
    ///   - radius: The row's corner radius, the same as its fill's.
    public func keyboardRing(_ isShown: Bool, radius: CGFloat) -> some View {
        overlay {
            RoundedRectangle(cornerRadius: radius)
                .strokeBorder(.tint.opacity(0.5), lineWidth: isShown ? Spacing.tight : 0)
                .allowsHitTesting(false)
        }
    }
}

#if DEBUG
/// What a control in a part's preview does.
@MainActor func nothing() {}
#endif
