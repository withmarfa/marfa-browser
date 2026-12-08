import BrowserDesign
import SwiftUI

/// What the floating bars are made of, which the toolbar sets for a whole page.
enum Ground: String, CaseIterable, Identifiable {
    case classic = "Classic"
    case glass = "Glass"
    case clear = "Clear glass"
    var id: Self { self }
}

extension View {
    /// Draws the floating bars in this view on a ground.
    @ViewBuilder func ground(_ ground: Ground) -> some View {
        switch ground {
        case .classic: environment(\.interfaceStyle, .classic)
        case .glass: environment(\.interfaceStyle, .glass)
        case .clear:
            environment(\.interfaceStyle, .glass)
                .environment(
                    \.floatingSurfaceOverride,
                    FloatingSurfaceOverride { content in AnyView(content.glassEffect(.clear, in: Capsule())) })
        }
    }
}

/// An open bar drawn as `BottomBar` draws one, with room to change its spacing and height.
struct ProtoBar<Content: View>: View {
    var spacing: CGFloat = Spacing.tight
    var inset: CGFloat = Spacing.step6
    var height: CGFloat = PartSize.bottomBar
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: spacing) { content }
            .padding(.horizontal, inset)
            .frame(height: height)
            .textStyle(.body)
            .foregroundStyle(DesignColor.text)
            .lineLimit(1)
            .fixedSize()
            .floatingSurface(in: Capsule(), shadow: .bar)
    }
}

/// A folded bar drawn as `BottomBar` draws one.
struct ProtoFolded<Content: View>: View {
    var inset: CGFloat = Spacing.step4
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 0) { content }
            .padding(.horizontal, inset)
            .frame(height: PartSize.bottomBarFolded)
            .environment(\.barIsFolded, true)
            .textStyle(.body)
            .foregroundStyle(DesignColor.text)
            .lineLimit(1)
            .fixedSize()
            .floatingSurface(in: Capsule(), shadow: .bar)
    }
}

/// A hairline like `BarRule`, with its own room either side.
struct ProtoRule: View {
    var leading: CGFloat = Spacing.step8
    var trailing: CGFloat = Spacing.step8

    var body: some View {
        Rectangle()
            .fill(DesignColor.line)
            .frame(width: Spacing.hairline)
            .padding(.vertical, Spacing.step12)
            .padding(.leading, leading)
            .padding(.trailing, trailing)
    }
}

/// A fixed gap between groups.
struct ProtoGap: View {
    var width: CGFloat
    var body: some View { Color.clear.frame(width: width, height: 1) }
}

/// The one word action, on a rounded rectangle instead of a capsule.
struct SquareWordButtonStyle: ButtonStyle {
    var radius: CGFloat = Radius.row
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(prominent ? DesignColor.onAccent : DesignColor.text)
            .padding(.leading, Spacing.related)
            .padding(.trailing, Spacing.step12)
            .frame(height: PartSize.bottomBarButton)
            .background(
                prominent ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(
                    configuration.isPressed ? DesignColor.current : DesignColor.controlFill),
                in: RoundedRectangle(cornerRadius: radius))
            .contentShape(RoundedRectangle(cornerRadius: radius))
    }
}

/// A word action drawn with ``SquareWordButtonStyle``.
struct SquareWordButton: View {
    let word: String
    let symbol: Symbol
    var radius: CGFloat = Radius.row
    var prominent = false

    var body: some View {
        Button {} label: {
            HStack(spacing: Spacing.step6) {
                SymbolIcon(symbol, size: PartSize.smallIcon)
                Text(verbatim: word)
            }
        }
        .buttonStyle(SquareWordButtonStyle(radius: radius, prominent: prominent))
    }
}

/// Made-up loudness for a recording, the same every time.
enum Sound {
    static let levels: [Float] = (0..<160).map { index in
        let x = Double(index)
        let swell = 0.55 + 0.35 * sin(x / 9) * cos(x / 23)
        let grain = 0.25 * abs(sin(x * 1.7) * cos(x * 0.61))
        return Float(min(1, max(0.08, swell + grain - 0.15)))
    }
    static let played = 0.58
}

/// A small waveform that also shows how much has played: bars 2 wide and 2 apart.
struct MiniWaveform: View {
    var levels: [Float] = Sound.levels
    var played: Double = Sound.played
    var height: CGFloat = 20

    var body: some View {
        Canvas { context, size in
            let count = Int(size.width / 4)
            guard count > 0 else { return }
            for bar in 0..<count {
                let start = bar * levels.count / count
                let end = max(start + 1, (bar + 1) * levels.count / count)
                let level = CGFloat(levels[start..<min(end, levels.count)].max() ?? 0)
                let barHeight = max(2, level * size.height)
                let rect = CGRect(x: CGFloat(bar) * 4, y: (size.height - barHeight) / 2, width: 2, height: barHeight)
                let isPlayed = Double(bar) / Double(count) < played
                context.fill(
                    Path(roundedRect: rect, cornerRadius: 1),
                    with: isPlayed ? .color(.accentColor) : .style(DesignColor.controlFillStrong))
            }
        }
        .frame(height: height)
    }
}

/// A thin track of how far something has got.
struct ProtoTrack: View {
    var value: Double
    var height: CGFloat = 4

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(DesignColor.controlFillStrong)
                Capsule().fill(Color.accentColor).frame(width: proxy.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: height)
    }
}

/// A ring of how far something has got, around a control or alone.
struct ProtoRing: View {
    var value: Double
    var size: CGFloat = 22
    var line: CGFloat = 2.5

    var body: some View {
        ZStack {
            Circle().stroke(DesignColor.controlFillStrong, lineWidth: line)
            Circle().trim(from: 0, to: value).stroke(Color.accentColor, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }
}

/// A quiet reading in a bar: tabular figures in the secondary colour.
struct ProtoReading: View {
    let text: String
    var body: some View {
        Text(verbatim: text).textStyle(.callout).monospacedDigit().foregroundStyle(DesignColor.textSecondary)
    }
}
