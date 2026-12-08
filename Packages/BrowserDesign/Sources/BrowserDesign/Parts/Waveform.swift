import SwiftUI

/// A recording drawn as bars, centred on a line, the part already played darker and the rest light.
///
/// The bars are 3 wide and 2 apart, and as many as fit the width. On a recording's page it is 72 high, played in the
/// accent, and shows the sound only. In the bottom bar it is 18 high, played in grey, inside ``WaveformScrubber``,
/// which makes it seek.
public struct Waveform: View {
    /// Where a waveform is drawn, which sets its height and the color of its played part.
    public enum Style: Sendable {
        /// A recording's page: 72 high, played in the accent.
        case page
        /// The bottom bar: 18 high, played in grey.
        case bar

        var height: CGFloat {
            switch self {
            case .page: PartSize.waveform
            case .bar: PartSize.barWaveform.height
            }
        }

        var playedColor: AnyShapeStyle {
            switch self {
            case .page: AnyShapeStyle(.tint)
            case .bar: AnyShapeStyle(DesignColor.textSecondary)
            }
        }
    }

    private let levels: [Float]
    private let played: Double
    private let style: Style

    /// Creates a waveform.
    ///
    /// - Parameters:
    ///   - levels: How loud each stretch of the recording is, from 0 to 1, from its start. Any number of them: the
    ///     bars take the loudest level of the stretch each covers.
    ///   - played: How much of the recording has played, from 0 to 1.
    ///   - style: Where the waveform is drawn.
    public init(levels: [Float], played: Double, style: Style = .page) {
        self.levels = levels
        self.played = played
        self.style = style
    }

    public var body: some View {
        Canvas { context, size in
            let bars = Self.bars(levels, fitting: size.width)
            let playedCount = Self.playedCount(of: bars.count, played: played)
            var rest = Path()
            var playedPart = Path()
            for (index, level) in bars.enumerated() {
                if index < playedCount {
                    playedPart.addPath(Self.path(index, level, in: size))
                } else {
                    rest.addPath(Self.path(index, level, in: size))
                }
            }
            context.fill(rest, with: .style(DesignColor.controlFillStrong))
            context.fill(playedPart, with: .style(style.playedColor))
        }
        .frame(height: style.height)
        .accessibilityHidden(true)
    }

    /// The bars that fit `width`, each the loudest of the levels it covers.
    static func bars(_ levels: [Float], fitting width: CGFloat) -> [Float] {
        let step = PartSize.waveBar + PartSize.waveGap
        let count = Int(((width + PartSize.waveGap) / step).rounded(.down))
        guard count > 0, !levels.isEmpty else { return [] }
        return (0..<count).map { index in
            let start = index * levels.count / count
            let end = max((index + 1) * levels.count / count, start + 1)
            return levels[start..<min(end, levels.count)].max() ?? 0
        }
    }

    /// How many of `count` bars are played.
    static func playedCount(of count: Int, played: Double) -> Int {
        Int((min(max(played, 0), 1) * Double(count)).rounded())
    }

    private static func path(_ index: Int, _ level: Float, in size: CGSize) -> Path {
        let step = PartSize.waveBar + PartSize.waveGap
        let height = min(max(CGFloat(level) * size.height, PartSize.waveFloor), size.height)
        let bar = CGRect(
            x: CGFloat(index) * step, y: (size.height - height) / 2, width: PartSize.waveBar, height: height)
        return Path(roundedRect: bar, cornerRadius: PartSize.waveBar / 2)
    }
}

#if DEBUG
struct WaveformGallery: View {
    static let levels: [Float] = (0..<240).map { index in
        let wave = abs(sin(Double(index) * 0.21)) * 0.55 + abs(sin(Double(index) * 0.057)) * 0.4
        return Float(min(max(wave, 0.05), 1))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step24) {
            Waveform(levels: Self.levels, played: 0.38)
            Waveform(levels: Self.levels, played: 0)
            Waveform(levels: Self.levels, played: 1)
            Waveform(levels: [0, 0, 0, 0], played: 0.5)
        }
        .padding(Spacing.pageMargin)
        .frame(width: 720)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") {
    WaveformGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    WaveformGallery().preferredColorScheme(.dark)
}
#endif
