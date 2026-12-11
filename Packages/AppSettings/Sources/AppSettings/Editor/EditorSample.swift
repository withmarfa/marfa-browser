import BrowserCore
import BrowserDesign
import SwiftUI

extension EditorPageWidth {
    /// The column's width in points, from the design's page widths.
    var points: CGFloat {
        switch self {
        case .narrow: PageWidth.narrow.rawValue
        case .standard: PageWidth.reading.rawValue
        case .wide: PageWidth.sound.rawValue
        }
    }

    /// The share of the widest column this width takes.
    var share: CGFloat { points / EditorPageWidth.wide.points }
}

/// A short passage drawn with the person's font, code font, size and page width, on a page on its desk, so a choice can
/// be judged as it is made.
///
/// The page takes the share of the room that the width takes of the widest, so the three widths differ and keep their
/// proportions at any window width.
struct EditorSample: View {
    let font: String
    let codeFont: String
    let size: Int
    let width: EditorPageWidth

    private static let headingSize = TextStyle.title2.pointSize / TextStyle.reading.pointSize
    private static let codeSize = 0.9
    private static let lineRatio = TextStyle.reading.linePoints / TextStyle.reading.pointSize

    var body: some View {
        ShareOfWidth(share: width.share) {
            PageSheet { passage }
        }
        .padding(Spacing.step8)
        .background(DesignColor.desk, in: .rect(cornerRadius: Radius.surface))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Words.sample.string)
    }

    private var passage: some View {
        let body = Double(size)
        return VStack(alignment: .leading, spacing: Spacing.step8) {
            Text(Words.sampleHeading.string)
                .font(text(size: body * Self.headingSize).weight(.semibold))
                .lineHeight(.exact(points: body * Self.headingSize * Self.lineRatio))
            Text(Words.sampleSentence.string)
                .font(text(size: body))
                .lineHeight(.exact(points: body * Self.lineRatio))
            Text(Words.sampleCode.string)
                .font(code(size: body * Self.codeSize))
                .lineHeight(.exact(points: body * Self.codeSize * Self.lineRatio))
                .padding(.horizontal, Spacing.step6)
                .padding(.vertical, Spacing.tight)
                .background(DesignColor.desk, in: .rect(cornerRadius: Radius.row))
        }
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(DesignColor.text)
        .padding(Spacing.textEdge)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func text(size: Double) -> Font {
        font == AppPreferences.systemFont ? .system(size: size) : .custom(font, size: size)
    }

    private func code(size: Double) -> Font {
        codeFont == AppPreferences.systemFont ? .system(size: size, design: .monospaced) : .custom(codeFont, size: size)
    }
}

/// Gives its one child a share of the width it is offered and the height the child itself needs, centred.
private struct ShareOfWidth: Layout {
    let share: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        let room = proposal.width ?? subview.sizeThatFits(.unspecified).width
        let size = subview.sizeThatFits(ProposedViewSize(width: room * share, height: nil))
        return CGSize(width: room, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let subview = subviews.first else { return }
        let size = subview.sizeThatFits(ProposedViewSize(width: bounds.width * share, height: nil))
        subview.place(
            at: CGPoint(x: bounds.midX, y: bounds.minY), anchor: .top,
            proposal: ProposedViewSize(width: size.width, height: size.height))
    }
}
