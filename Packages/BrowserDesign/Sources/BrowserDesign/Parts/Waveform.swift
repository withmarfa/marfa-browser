import SwiftUI

/// A recording drawn as bars, centred on a line, the part already played in the accent and the rest grey.
///
/// The bars are 3 wide and 2 apart in a band 72 high, and as many as fit the width. It shows the sound and is not a
/// control: playback is in the bottom bar.
public struct Waveform: View {
    private let levels: [Float]
    private let played: Double
    private let inBar: Bool

    /// Creates a waveform.
    ///
    /// - Parameters:
    ///   - levels: How loud each stretch of the recording is, from 0 to 1, from its start. Any number of them: the
    ///     bars take the loudest level of the stretch each covers.
    ///   - played: How much of the recording has played, from 0 to 1.
    public init(levels: [Float], played: Double, inBar: Bool = false) {
        self.levels = levels
        self.played = played
        self.inBar = inBar
    }

    public var body: some View {
        ZStack {
            Canvas { context, size in
                let bars = Self.bars(levels, fitting: size.width)
                for (index, level) in bars.enumerated() {
                    context.fill(Self.path(index, level, in: size), with: .foreground)
                }
            }
            .foregroundStyle(DesignColor.controlFillStrong)
            Canvas { context, size in
                let bars = Self.bars(levels, fitting: size.width)
                let playedCount = Self.playedCount(of: bars.count, played: played)
                for (index, level) in bars.enumerated() where index < playedCount {
                    context.fill(Self.path(index, level, in: size), with: .foreground)
                }
            }
            .foregroundStyle(inBar ? AnyShapeStyle(DesignColor.textSecondary) : AnyShapeStyle(.tint))
        }
        .frame(height: inBar ? 18 : PartSize.waveform)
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
