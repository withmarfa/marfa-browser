import BrowserDesign
import SwiftUI

/// Round 3: one final form of each bar, from August's review of round 2.
///
/// Every bar uses the same control sizes: a bar 40 high (or 44 to compare), circles 28 round that show on hover, when
/// on and when pressed, and a grey word button 28 high with corners of 8.
enum FinalSize {
    static let circle: CGFloat = 28
    static let wordHeight: CGFloat = 28
    static let wordRadius: CGFloat = Radius.row
    static let foldedHeight: CGFloat = 32
}

/// The bar height the round 3 page shows, which its toolbar sets.
extension EnvironmentValues {
    @Entry var finalBarHeight: CGFloat = 40
}

/// An icon in a final bar: a 28 circle under it on hover, when on, and when pressed.
struct FinalIconStyle: ButtonStyle {
    var isOn = false
    var isMain = false

    func makeBody(configuration: Configuration) -> some View {
        FinalIconBody(configuration: configuration, isOn: isOn, isMain: isMain)
    }
}

private struct FinalIconBody: View {
    let configuration: ButtonStyleConfiguration
    let isOn: Bool
    let isMain: Bool
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let destructive = configuration.role == .destructive
        configuration.label
            .foregroundStyle(destructive ? DesignColor.destructive : DesignColor.text)
            .frame(width: FinalSize.circle, height: FinalSize.circle)
            .background(fill(destructive: destructive), in: Circle())
            .contentShape(Circle())
            .onHover { isHovered = $0 }
            .opacity(isEnabled ? 1 : 0.3)
            .animation(.easeOut(duration: 0.12), value: isHovered)
    }

    private func fill(destructive: Bool) -> Color {
        if configuration.isPressed || isOn { return DesignColor.current }
        if isHovered { return destructive ? DesignColor.destructive.opacity(0.12) : DesignColor.hover }
        return isMain ? DesignColor.controlFill : .clear
    }
}

struct FinalIcon: View {
    let symbol: Symbol
    var size: CGFloat = IconSize.button
    var isOn = false
    var isMain = false
    var destructive = false
    var name = ""

    var body: some View {
        Button(role: destructive ? .destructive : nil) {} label: { SymbolIcon(symbol, size: size) }
            .buttonStyle(FinalIconStyle(isOn: isOn, isMain: isMain))
            .help(name)
    }
}

/// The grey word button, 28 high with corners of 8, with a hover.
struct FinalWordButton: View {
    let word: String
    let symbol: Symbol

    var body: some View {
        Button {} label: {
            HStack(spacing: Spacing.step6) {
                SymbolIcon(symbol, size: PartSize.smallIcon)
                Text(verbatim: word)
            }
        }
        .buttonStyle(FinalWordStyle())
    }
}

private struct FinalWordStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        FinalWordBody(configuration: configuration)
    }
}

private struct FinalWordBody: View {
    let configuration: ButtonStyleConfiguration
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .foregroundStyle(DesignColor.text)
            .padding(.leading, Spacing.related)
            .padding(.trailing, Spacing.step12)
            .frame(height: FinalSize.wordHeight)
            .background(
                configuration.isPressed ? DesignColor.current : isHovered ? DesignColor.controlFillStrong : DesignColor.controlFill,
                in: RoundedRectangle(cornerRadius: FinalSize.wordRadius))
            .contentShape(RoundedRectangle(cornerRadius: FinalSize.wordRadius))
            .onHover { isHovered = $0 }
    }
}

/// A final open bar.
struct FinalBar<Content: View>: View {
    @Environment(\.finalBarHeight) private var height
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: Spacing.tight) { content }
            .padding(.horizontal, (height - FinalSize.circle) / 2)
            .frame(height: height)
            .textStyle(.body)
            .foregroundStyle(DesignColor.text)
            .lineLimit(1)
            .fixedSize()
            .floatingSurface(in: Capsule(), shadow: .bar)
    }
}

/// A final folded bar: one control, in a capsule 32 high.
struct FinalFolded<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 0) { content }
            .padding(.horizontal, (FinalSize.foldedHeight - FinalSize.circle) / 2)
            .frame(height: FinalSize.foldedHeight)
            .foregroundStyle(DesignColor.text)
            .fixedSize()
            .floatingSurface(in: Capsule(), shadow: .bar)
    }
}

/// A hairline between groups in a final bar.
struct FinalRule: View {
    var leading: CGFloat = Spacing.step6
    var trailing: CGFloat = Spacing.step6

    var body: some View {
        Rectangle().fill(DesignColor.line).frame(width: Spacing.hairline, height: 16)
            .padding(.leading, leading).padding(.trailing, trailing)
    }
}

/// The paragraph style menu, with the same hover as the icons.
struct FinalStyleMenu: View {
    @State private var isHovered = false

    var body: some View {
        Menu {
            ForEach(FormattingParts.styles, id: \.self) { Toggle($0, isOn: .constant($0 == "Body")) }
        } label: {
            HStack(spacing: Spacing.step6) {
                Text(verbatim: "Body")
                SymbolIcon(.chevronUpDown, size: IconSize.crumbChevron).foregroundStyle(DesignColor.textSecondary)
            }
            .padding(.leading, Spacing.related)
            .padding(.trailing, Spacing.step8)
            .frame(height: FinalSize.circle)
            .background(isHovered ? DesignColor.hover : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { isHovered = $0 }
    }
}

@MainActor enum Final {
    /// Icons a little larger than today's, which looked small in round 2.
    static func markSize(_ mark: FormattingParts.Mark) -> CGFloat {
        switch mark.name {
        case "Bold", "Italic": 14
        case "Strikethrough", "Code": 16
        default: 16
        }
    }

    static func marks(_ marks: [FormattingParts.Mark], on: Set<String> = []) -> some View {
        ForEach(marks) { mark in
            FinalIcon(symbol: mark.symbol, size: markSize(mark), isOn: on.contains(mark.name), name: mark.name)
        }
    }

    static var formatting: some View {
        FinalBar {
            FinalStyleMenu()
            ProtoGap(width: 8)
            marks(FormattingParts.marks, on: ["Bold"])
            ProtoGap(width: 8)
            marks(FormattingParts.lists)
            ProtoGap(width: 8)
            marks(FormattingParts.blocks)
            FinalRule()
            FinalIcon(symbol: .chevronDown, size: IconSize.mark, name: "Hide Formatting Bar")
        }
    }

    static var formattingFolded: some View {
        FinalFolded { FinalIcon(symbol: .textSize, size: IconSize.smallButton, name: "Show Formatting Bar") }
    }

    static var player: some View {
        FinalBar {
            FinalIcon(symbol: .skipBack, name: "Back 15 Seconds")
            FinalIcon(symbol: .pause, size: IconSize.glyph, isMain: true, name: "Pause")
            FinalIcon(symbol: .skipForward, name: "Forward 15 Seconds")
            ProtoReading(text: "1:54").padding(.leading, Spacing.step6)
            MiniWaveform(height: 18).frame(width: 240).padding(.horizontal, Spacing.step8)
            ProtoReading(text: "3:18")
            BarValue(Text(verbatim: "1×"), .speed) {}.environment(\.barIsFolded, true)
            FinalRule()
            FinalIcon(symbol: .chevronDown, size: IconSize.mark, name: "Hide Controls")
        }
    }

    static var playerFolded: some View {
        FinalFolded {
            Button {} label: {
                ZStack {
                    ProtoRing(value: Sound.played, size: 22, line: 2)
                    SymbolIcon(.pause, size: 9)
                }
            }
            .buttonStyle(FinalIconStyle())
            .help("Pause")
        }
    }

    static var selection: some View {
        FinalBar {
            Text(verbatim: "3 Items Selected").fontWeight(.semibold)
                .padding(.leading, Spacing.step8).padding(.trailing, Spacing.step4)
            FinalRule()
            FinalWordButton(word: "Move to Library", symbol: .library).padding(.trailing, Spacing.step4)
            FinalIcon(symbol: .tag, name: "Add Tag")
            FinalIcon(symbol: .collection, name: "Add to Collection")
            FinalIcon(symbol: .archive, name: "Archive")
            FinalIcon(symbol: .bin, destructive: true, name: "Move to Bin")
            FinalRule(leading: Spacing.step6, trailing: 0)
            FinalIcon(symbol: .close, size: IconSize.selectionClose, name: "Deselect All")
        }
    }
}

/// Round 3: each bar today, then its final form, with hover on every control.
struct FinalPage: View {
    @Environment(\.finalBarHeight) private var height

    private struct Pair: Identifiable {
        let id: String
        let title: String
        let change: String
        let today: Option
        let final: Option
    }

    private var pairs: [Pair] {
        [
            Pair(id: "formatting", title: "Formatting bar",
                 change: "The same controls, a smaller bar, slightly larger icons, and 28 circles that show on hover and when on.",
                 today: Option(id: "t1", title: "Today", detail: "", isToday: true) { AnyView(RealBar(kind: .formatting)) },
                 final: Option(id: "n1", title: "Final", detail: "") { AnyView(Final.formatting) }),
            Pair(id: "formattingFolded", title: "Formatting bar, folded",
                 change: "The formatting icon alone. Click it to open the bar.",
                 today: Option(id: "t2", title: "Today", detail: "", isToday: true, placement: .corner) { AnyView(RealBar(kind: .folded)) },
                 final: Option(id: "n2", title: "Final", detail: "", placement: .corner) { AnyView(Final.formattingFolded) }),
            Pair(id: "player", title: "Audio player",
                 change: "The waveform replaces the slider; everything else stays. Where an item has no waveform, today's slider stays.",
                 today: Option(id: "t3", title: "Today", detail: "", isToday: true) { AnyView(RealPlayer()) },
                 final: Option(id: "n3", title: "Final", detail: "") { AnyView(Final.player) }),
            Pair(id: "playerFolded", title: "Audio player, folded",
                 change: "Pause inside a ring that fills as it plays. No time. Still to settle: how it opens again without the arrow.",
                 today: Option(id: "t4", title: "Today", detail: "", isToday: true, placement: .corner) { AnyView(RealFoldedPlayer()) },
                 final: Option(id: "n4", title: "Final", detail: "", placement: .corner) { AnyView(Final.playerFolded) }),
            Pair(id: "selection", title: "Selection bar",
                 change: "Move to Library grey, 28 high with corners of 8; Close nearer its rule.",
                 today: Option(id: "t5", title: "Today", detail: "", isToday: true) { AnyView(RealBar(kind: .selection)) },
                 final: Option(id: "n5", title: "Final", detail: "") { AnyView(Final.selection) }),
        ]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text("Today on the left, the final form on the right. Hover over any control: every circle is 28 round, in a bar \(Int(height)) high. Switch the height in the toolbar.")
                    .foregroundStyle(.secondary)
                ForEach(pairs) { pair in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(pair.title).font(.title3.weight(.semibold))
                        Text(pair.change).foregroundStyle(.secondary)
                        HStack(alignment: .top, spacing: 20) {
                            FinalCard(option: pair.today)
                            FinalCard(option: pair.final)
                        }
                    }
                }
            }
            .padding(20)
        }
    }
}

private struct FinalCard: View {
    let option: Option
    @State private var width: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(option.isToday ? "Today" : "Final").font(.headline)
                    .foregroundStyle(option.isToday ? Color.secondary : Color.primary)
                Spacer()
                Text(verbatim: "\(Int(width.rounded())) pt wide").font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            page
                .frame(height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(DesignColor.line) }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var page: some View {
        let bar = option.bar().onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        switch option.placement {
        case .centre: PageUnderBar().bottomBar { bar }
        case .corner: PageUnderBar().overlay(alignment: .bottomTrailing) { bar.padding(Spacing.step16) }
        }
    }
}
