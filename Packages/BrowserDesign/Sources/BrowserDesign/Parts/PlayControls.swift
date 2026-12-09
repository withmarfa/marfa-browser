import SwiftUI

/// A recording's waveform in the bottom bar, where it takes the scrubber's place: the played part grey, the rest
/// light, and a click or a drag moves to that point.
///
/// It is 240 wide, with 8 clear at each side. It takes focus as the system's slider does, by keyboard when Keyboard
/// Navigation is on and never by a click, and Left and Right Arrow step back and forward. Assistive apps cannot read
/// a drawing, so give it the system's slider with `accessibilityRepresentation(representation:)`.
public struct WaveformScrubber: View {
    private let levels: [Float]
    private let played: Double
    private let onScrub: (Double) -> Void
    private let onSeek: (Double) -> Void
    private let onStep: (Int) -> Void

    /// Creates a waveform that seeks.
    ///
    /// - Parameters:
    ///   - levels: How loud each stretch of the recording is, from 0 to 1, from its start.
    ///   - played: How much of the recording has played, or is held while a drag is under way, from 0 to 1.
    ///   - onScrub: Called as a drag moves, with the point under the pointer from 0 to 1.
    ///   - onSeek: Called when a click or a drag ends, with the point to play from, from 0 to 1.
    ///   - onStep: Called with -1 for Left Arrow and 1 for Right Arrow.
    public init(
        levels: [Float], played: Double, onScrub: @escaping (Double) -> Void, onSeek: @escaping (Double) -> Void,
        onStep: @escaping (Int) -> Void
    ) {
        self.levels = levels
        self.played = played
        self.onScrub = onScrub
        self.onSeek = onSeek
        self.onStep = onStep
    }

    public var body: some View {
        GeometryReader { geometry in
            Waveform(levels: levels, played: played, style: .bar)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { onScrub(Self.fraction(at: $0.location.x, of: geometry.size.width)) }
                        .onEnded { onSeek(Self.fraction(at: $0.location.x, of: geometry.size.width)) })
        }
        .scaledFrame(width: PartSize.barWaveform.width, height: PartSize.bottomBarButton)
        .contentShape(.focusEffect, RoundedRectangle(cornerRadius: Radius.row))
        .focusable(interactions: .activate)
        .onKeyPress(.leftArrow) {
            onStep(-1)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            onStep(1)
            return .handled
        }
        .padding(.horizontal, Spacing.step8)
    }

    /// Where `x` falls along `width`, from 0 to 1.
    static func fraction(at x: CGFloat, of width: CGFloat) -> Double {
        Double(min(max(x / max(width, 1), 0), 1))
    }
}

/// Play or pause inside a ring that fills as a recording plays: the folded audio player's one control.
///
/// Put it in a `Button` with ``BarIconButtonStyle``, named Play or Pause, with the time as its value.
public struct PlayRing: View {
    private let isPlaying: Bool
    private let played: Double

    /// Creates the ring.
    ///
    /// - Parameters:
    ///   - isPlaying: Whether the recording is playing, which shows pause instead of play.
    ///   - played: How much of the recording has played, from 0 to 1.
    public init(isPlaying: Bool, played: Double) {
        self.isPlaying = isPlaying
        self.played = played
    }

    public var body: some View {
        ZStack {
            Circle().stroke(DesignColor.controlFillStrong, lineWidth: PartSize.playRingLine)
            Circle().trim(from: 0, to: min(max(played, 0), 1))
                .stroke(
                    DesignColor.textSecondary,
                    style: StrokeStyle(lineWidth: PartSize.playRingLine, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            SymbolIcon(isPlaying ? .pause : .play, size: IconSize.crumbChevron)
        }
        .padding(PartSize.playRingLine / 2)
        .scaledFrame(width: PartSize.playRing, height: PartSize.playRing)
    }
}

#if DEBUG
struct PlayControlsGallery: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step16) {
            WaveformScrubber(levels: WaveformGallery.levels, played: 0.38, onScrub: { _ in }, onSeek: { _ in }) { _ in }
            WaveformScrubber(levels: WaveformGallery.levels, played: 0, onScrub: { _ in }, onSeek: { _ in }) { _ in }
            HStack(spacing: Spacing.step16) {
                PlayRing(isPlaying: false, played: 0)
                PlayRing(isPlaying: true, played: 0.38)
                PlayRing(isPlaying: false, played: 1)
            }
        }
        .padding(Spacing.step32)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") {
    PlayControlsGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    PlayControlsGallery().preferredColorScheme(.dark)
}
#endif
