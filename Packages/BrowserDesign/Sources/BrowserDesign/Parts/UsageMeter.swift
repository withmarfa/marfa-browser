import SwiftUI

/// One figure a usage meter shows: a value in large monospaced digits, its name under it, and a quiet note after the
/// name.
public struct UsageFigure: Sendable {
    public let label: String
    public let value: String
    public let note: String?

    /// - Parameters:
    ///   - label: The figure's name, such as "Items", already in the interface's language.
    ///   - value: The figure, such as "4,812" or "6.2 GB".
    ///   - note: A quiet fact after the name, such as "2,946 files".
    public init(label: String, value: String, note: String? = nil) {
        self.label = label
        self.value = value
        self.note = note
    }
}

/// One kind in a usage meter's files bar: its share of the whole, its colour and its legend entry.
public struct UsagePart: Sendable {
    public let label: String
    public let value: String
    /// The kind's share of the whole, from 0 upward.
    ///
    /// The shares are divided by their sum, so they need not add to 1.
    public let share: Double
    public let family: TypeFamily

    /// - Parameters:
    ///   - label: The kind's name, such as "Images", already in the interface's language.
    ///   - value: Its size, such as "3.1 GB".
    ///   - share: Its share of the whole.
    ///   - family: The type family whose colour draws its segment.
    public init(label: String, value: String, share: Double, family: TypeFamily) {
        self.label = label
        self.value = value
        self.share = share
        self.family = family
    }
}

/// The segment widths of a usage bar.
enum UsageBar {
    /// The width of each segment of a bar `length` long, with `gap` between neighbours.
    ///
    /// Each segment's width is its share of the room the gaps leave. A kind with a share above zero is never drawn
    /// narrower than `sliver`: the width it is short is taken from the largest segment, so the widths and the gaps
    /// fill the bar exactly. A zero share has no width.
    static func widths(shares: [Double], length: CGFloat, gap: CGFloat, sliver: CGFloat) -> [CGFloat] {
        guard !shares.isEmpty else { return [] }
        let positive = shares.map { max($0, 0) }
        let total = positive.reduce(0, +)
        guard total > 0 else { return Array(repeating: 0, count: shares.count) }
        let room = max(length - gap * CGFloat(shares.count - 1), 0)
        var widths = positive.map { room * CGFloat($0 / total) }
        var deficit: CGFloat = 0
        for index in widths.indices where positive[index] > 0 && widths[index] < sliver {
            deficit += sliver - widths[index]
            widths[index] = sliver
        }
        while deficit > 0 {
            guard let largest = widths.indices.max(by: { widths[$0] < widths[$1] }) else { break }
            let take = min(deficit, widths[largest] - sliver)
            guard take > 0 else { break }
            widths[largest] -= take
            deficit -= take
        }
        return widths
    }

    /// The sentence VoiceOver reads for the whole meter: the figures, then the kinds, separated by commas and
    /// closed by a full stop.
    static func spokenSentence(figures: [UsageFigure], parts: [UsagePart]) -> String {
        let figureWords = figures.map { figure in
            [figure.value, figure.label, figure.note].compactMap { $0 }.joined(separator: " ")
        }
        let partWords = parts.map { "\($0.label) \($0.value)" }
        let all = [figureWords.joined(separator: ", "), partWords.joined(separator: ", ")].filter { !$0.isEmpty }
        return all.joined(separator: "; ") + "."
    }
}

/// What a Marfa holds and has room for: a few figures side by side, then one bar of the files divided by kind, and a
/// legend of each kind with its size.
///
/// The figures are in Title 1's size and weight, in monospaced digits, and a changed figure animates. The bar is 10
/// high, with capsule ends and 2 between its segments; a kind too small to see is drawn 2 wide, and the room it takes
/// comes from the largest kind. VoiceOver reads the whole meter as one sentence.
public struct UsageMeter: View {
    /// Between the figures side by side.
    private static let figureGap: CGFloat = 40
    /// Between the entries of the legend.
    private static let legendGap: CGFloat = 20
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let figures: [UsageFigure]
    private let parts: [UsagePart]

    /// - Parameters:
    ///   - figures: Three or four figures, side by side.
    ///   - parts: The kinds of file, with their shares. With none, no bar or legend is drawn.
    public init(figures: [UsageFigure], parts: [UsagePart] = []) {
        self.figures = figures
        self.parts = parts
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step12) {
            HStack(alignment: .top, spacing: Self.figureGap) {
                ForEach(Array(figures.enumerated()), id: \.offset) { _, figure in
                    VStack(alignment: .leading, spacing: Spacing.tight) {
                        Text(verbatim: figure.value)
                            .textStyle(.title1)
                            .fontWeight(.semibold)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(DesignColor.text)
                        HStack(spacing: Spacing.step4) {
                            Text(verbatim: figure.label)
                            if let note = figure.note {
                                Text(verbatim: note).foregroundStyle(DesignColor.textTertiary)
                            }
                        }
                        .textStyle(.callout)
                        .foregroundStyle(DesignColor.textSecondary)
                    }
                }
            }
            if !parts.isEmpty {
                bar
                legend
            }
        }
        .padding(.horizontal, Spacing.textEdge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Text(verbatim: UsageBar.spokenSentence(figures: figures, parts: parts)))
    }

    private var bar: some View {
        GeometryReader { proxy in
            let widths = UsageBar.widths(
                shares: parts.map(\.share), length: proxy.size.width, gap: Spacing.segment,
                sliver: PartSize.usageSliver)
            ZStack(alignment: .leading) {
                Capsule().fill(DesignColor.controlFill)
                HStack(spacing: Spacing.segment) {
                    ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                        Rectangle()
                            .fill(part.family.color)
                            .frame(width: widths[index])
                    }
                }
                .frame(maxHeight: .infinity)
                .animation(Motion.animation(reduceMotion: reduceMotion), value: parts.map(\.share))
            }
            .clipShape(.capsule)
        }
        .frame(height: PartSize.usageBar)
        .padding(.top, Spacing.step4)
        .accessibilityHidden(true)
    }

    /// The kinds in one line, as many as fit; in a narrow column they stack.
    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Self.legendGap) { legendEntries }
            VStack(alignment: .leading, spacing: Spacing.step6) { legendEntries }
        }
        .accessibilityHidden(true)
    }

    private var legendEntries: some View {
        ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
            HStack(spacing: Spacing.step6) {
                RoundedRectangle(cornerRadius: Radius.swatch)
                    .fill(part.family.color)
                    .frame(width: PartSize.swatch, height: PartSize.swatch)
                Text(verbatim: part.label)
                    .foregroundStyle(DesignColor.text)
                Text(verbatim: part.value)
                    .monospacedDigit()
                    .foregroundStyle(DesignColor.textSecondary)
            }
            .textStyle(.callout)
            .fixedSize()
        }
    }
}

#if DEBUG
struct UsageMeterGallery: View {
    var body: some View {
        UsageMeter(
            figures: [
                UsageFigure(label: "Items", value: "4,812"),
                UsageFigure(label: "Files", value: "6.2 GB", note: "2,946 files"),
                UsageFigure(label: "Free space", value: "148 GB", note: "of 460 GB"),
            ],
            parts: [
                UsagePart(label: "Images", value: "3.1 GB", share: 3.1, family: .sky),
                UsagePart(label: "Audio and video", value: "1.9 GB", share: 1.9, family: .violet),
                UsagePart(label: "PDF", value: "0.9 GB", share: 0.9, family: .clay),
                UsagePart(label: "Other", value: "0.3 GB", share: 0.3, family: .slate),
            ]
        )
        .padding(.vertical, Spacing.step24)
        .frame(width: PageWidth.yourMarfa.rawValue)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") {
    UsageMeterGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    UsageMeterGallery().preferredColorScheme(.dark)
}
#endif
