import SwiftUI

/// A name with the controls that act on it: side by side, or the controls under the name when beside them the name
/// would have too little room.
///
/// Beside the controls, the name keeps the lesser of its width on one line and half the row, and wraps in what is left
/// of the row. With less room, as at a large text size, the controls go under the name at the row's trailing edge, so
/// the name never breaks inside a word. The controls take the room the name leaves, so controls that fill it, such as a
/// pop-up that grows with the row, end where they would alone. It lays out its first two views: the name, then the
/// controls.
struct NameAndControls: Layout {
    /// How the name and the controls line up while side by side: `.top` or `.center`.
    var alignment: VerticalAlignment
    /// The least room between the name and the controls beside it.
    var spacing: CGFloat
    /// The room between the name and the controls under it.
    var lineSpacing: CGFloat = Spacing.step8

    /// The sizes of the name and the controls in a row of one width, and whether they sit side by side.
    private struct Plan {
        var isBeside: Bool
        var name: CGSize
        var controls: CGSize
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count >= 2 else { return .zero }
        let width = rowWidth(proposal, subviews)
        let plan = plan(width, subviews)
        let height =
            plan.isBeside
            ? max(plan.name.height, plan.controls.height) : plan.name.height + lineSpacing + plan.controls.height
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count >= 2 else { return }
        let plan = plan(bounds.width, subviews)
        let controlsWidth = plan.isBeside ? bounds.width - plan.name.width - spacing : bounds.width
        let controlsTop: CGFloat
        if plan.isBeside {
            let height = max(plan.name.height, plan.controls.height)
            let top = { (part: CGSize) in alignment == .top ? bounds.minY : bounds.minY + (height - part.height) / 2 }
            subviews[0].place(at: CGPoint(x: bounds.minX, y: top(plan.name)), proposal: ProposedViewSize(plan.name))
            controlsTop = top(plan.controls)
        } else {
            subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(plan.name))
            controlsTop = bounds.minY + plan.name.height + lineSpacing
        }
        subviews[1].place(
            at: CGPoint(x: bounds.maxX - plan.controls.width, y: controlsTop),
            proposal: ProposedViewSize(width: controlsWidth, height: plan.controls.height))
    }

    /// The row's width: what it is offered, or with no finite offer, the name and the controls side by side.
    private func rowWidth(_ proposal: ProposedViewSize, _ subviews: Subviews) -> CGFloat {
        if let width = proposal.width, width.isFinite { return width }
        return subviews[0].sizeThatFits(.unspecified).width + spacing + subviews[1].sizeThatFits(.unspecified).width
    }

    private func plan(_ width: CGFloat, _ subviews: Subviews) -> Plan {
        let (name, controls) = (subviews[0], subviews[1])
        let nameAlone = name.sizeThatFits(.unspecified).width
        let room = width - controls.sizeThatFits(.unspecified).width - spacing
        guard room >= min(nameAlone, width / 2) else {
            let full = ProposedViewSize(width: width, height: nil)
            return Plan(isBeside: false, name: name.sizeThatFits(full), controls: controls.sizeThatFits(full))
        }
        let nameSize = name.sizeThatFits(ProposedViewSize(width: min(nameAlone, room), height: nil))
        let controlsSize = controls.sizeThatFits(ProposedViewSize(width: width - nameSize.width - spacing, height: nil))
        return Plan(isBeside: true, name: nameSize, controls: controlsSize)
    }
}
