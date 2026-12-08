import BrowserDesign
import SwiftUI

/// A page of the prototype, in the sidebar.
enum Page: String, CaseIterable, Identifiable {
    case glass, formatting, folded, player, selection, progress, final
    var id: Self { self }

    var title: String {
        switch self {
        case .glass: "Glass looks"
        case .formatting: "Formatting bar"
        case .folded: "Folded bars"
        case .player: "Audio player"
        case .selection: "Selection bar"
        case .progress: "Progress and context"
        case .final: "All bars, final pass"
        }
    }

    var round: String {
        switch self {
        case .glass: "Round 1: the glass"
        case .final: "Round 3: final pass"
        default: "Round 2: polish"
        }
    }

    var summary: String {
        switch self {
        case .glass: "Today's two looks and six kinds of glass, over text, colour and a photo."
        case .formatting: "Ways to make the open formatting bar narrower. Each card says how wide the bar is."
        case .folded: "The folded formatting bar and the folded player, in the page's corner."
        case .player: "A waveform or a progress line instead of the slider between the two times."
        case .selection: "A squarer word button, and less room before Close."
        case .progress: "Places in the app that could show progress or context in a bar."
        case .final: "Each bar today, then its final form."
        }
    }
}

enum Placement { case centre, corner }

/// One option on a page.
struct Option: Identifiable {
    let id: String
    let title: String
    let detail: String
    var isToday = false
    var placement = Placement.centre
    let bar: @MainActor () -> AnyView
}

@MainActor enum Options {
    static func of(_ page: Page) -> [Option] {
        switch page {
        case .glass: []
        case .formatting: formatting
        case .folded: folded
        case .player: player
        case .selection: selection
        case .progress: progress
        case .final: []
        }
    }

    // MARK: Formatting bar

    static let formatting: [Option] = [
        Option(id: "f0", title: "Today", detail: "Style, six marks, three lists, three blocks, then Hide. Groups 10 apart.", isToday: true) {
            AnyView(RealBar(kind: .formatting))
        },
        Option(id: "f1", title: "Tighter groups", detail: "The same controls, with the groups 4 apart instead of 10.") {
            AnyView(
                ProtoBar {
                    FormattingParts.styleMenu
                    ProtoGap(width: 4)
                    FormattingParts.buttons(FormattingParts.marks, on: ["Bold"])
                    ProtoGap(width: 4)
                    FormattingParts.buttons(FormattingParts.lists)
                    ProtoGap(width: 4)
                    FormattingParts.buttons(FormattingParts.blocks)
                    ProtoRule()
                    hide
                })
        },
        Option(id: "f2", title: "Blocks in More", detail: "Quote, Code Block and Table move into More, as the bar already does when a window is narrow.") {
            AnyView(
                ProtoBar {
                    FormattingParts.styleMenu
                    BarGap()
                    FormattingParts.buttons(FormattingParts.marks, on: ["Bold"])
                    BarGap()
                    FormattingParts.buttons(FormattingParts.lists)
                    BarGap()
                    BarMore { Button("Quote") {}; Button("Code Block") {}; Button("Table") {} }
                    ProtoRule()
                    hide
                })
        },
        Option(id: "f3", title: "Essentials", detail: "Style, Bold, Italic, Link and the lists; the rest in More.") {
            AnyView(
                ProtoBar {
                    FormattingParts.styleMenu
                    BarGap()
                    FormattingParts.buttons(Array(FormattingParts.marks.filter { ["Bold", "Italic", "Link"].contains($0.name) }), on: ["Bold"])
                    BarGap()
                    FormattingParts.buttons(FormattingParts.lists)
                    BarGap()
                    BarMore { Button("Strikethrough") {}; Button("Highlight") {}; Button("Code") {}; Button("Quote") {}; Button("Code Block") {}; Button("Table") {} }
                    ProtoRule()
                    hide
                })
        },
        Option(id: "f4", title: "Smaller bar", detail: "All the controls, the bar 40 high and the groups 6 apart. Smaller than the app's other bars.") {
            AnyView(
                ProtoBar(height: 40) {
                    FormattingParts.styleMenu
                    ProtoGap(width: 6)
                    FormattingParts.buttons(FormattingParts.marks, on: ["Bold"])
                    ProtoGap(width: 6)
                    FormattingParts.buttons(FormattingParts.lists)
                    ProtoGap(width: 6)
                    FormattingParts.buttons(FormattingParts.blocks)
                    ProtoRule(leading: 6, trailing: 4)
                    hide
                }
                .environment(\.barIsFolded, true))
        },
    ]

    private static var hide: some View {
        BarButton(.chevronDown, name: Text(verbatim: "Hide Formatting Bar"), iconSize: IconSize.mark) {}
    }

    // MARK: Folded bars

    static let folded: [Option] = [
        Option(id: "d0", title: "Formatting, today", detail: "The formatting icon and an arrow up.", isToday: true, placement: .corner) {
            AnyView(RealBar(kind: .folded))
        },
        Option(id: "d1", title: "Formatting, icon alone", detail: "One round button; a click anywhere on it opens the bar.", placement: .corner) {
            AnyView(
                BarButton(.textSize, name: Text(verbatim: "Show Formatting Bar"), iconSize: IconSize.smallButton) {}
                    .environment(\.barIsFolded, true)
                    .frame(width: PartSize.bottomBarFolded, height: PartSize.bottomBarFolded)
                    .foregroundStyle(DesignColor.text)
                    .floatingSurface(in: Capsule(), shadow: .bar))
        },
        Option(id: "d2", title: "Formatting, with the style", detail: "Shows the paragraph style where the caret is, so the folded bar still tells you something.", placement: .corner) {
            AnyView(
                ProtoFolded(inset: Spacing.step8) {
                    SymbolIcon(.textSize, size: IconSize.smallButton).padding(.trailing, Spacing.step6)
                    Text(verbatim: "Heading").textStyle(.callout)
                    SymbolIcon(.chevronUp, size: IconSize.crumbChevron).foregroundStyle(DesignColor.textSecondary)
                        .padding(.leading, Spacing.step6)
                })
        },
        Option(id: "d3", title: "Player, today", detail: "Play and the time played.", isToday: true, placement: .corner) {
            AnyView(RealFoldedPlayer())
        },
        Option(id: "d4", title: "Player, ring", detail: "Play inside a ring that fills as it plays, and the time.", placement: .corner) {
            AnyView(
                ProtoFolded {
                    ZStack {
                        ProtoRing(value: Sound.played, size: 24, line: 2)
                        SymbolIcon(.pause, size: 10)
                    }
                    .frame(width: 28, height: 28)
                    ProtoReading(text: "1:54").padding(.horizontal, Spacing.step6)
                    BarButton(.chevronUp, .showControls, iconSize: IconSize.crumbChevron) {}
                })
        },
        Option(id: "d5", title: "Player, line", detail: "Play, the time, and a short progress line.", placement: .corner) {
            AnyView(
                ProtoFolded {
                    BarButton(.pause, .play, role: .main, iconSize: IconSize.mark) {}
                    ProtoReading(text: "1:54").padding(.horizontal, Spacing.step4)
                    ProtoTrack(value: Sound.played, height: 3).frame(width: 48).padding(.trailing, Spacing.step6)
                    BarButton(.chevronUp, .showControls, iconSize: IconSize.crumbChevron) {}
                })
        },
    ]

    // MARK: Audio player

    static let player: [Option] = [
        Option(id: "p0", title: "Today", detail: "Skip, play, skip, the time, the system slider, the length, the speed.", isToday: true) {
            AnyView(RealPlayer())
        },
        Option(id: "p1", title: "Waveform", detail: "The recording's own waveform replaces the slider; click or drag it to move.") {
            AnyView(
                ProtoBar {
                    playControls
                    ProtoReading(text: "1:54").padding(.leading, Spacing.step6)
                    MiniWaveform().frame(width: 240).padding(.horizontal, Spacing.step8)
                    ProtoReading(text: "3:18")
                    speed
                    ProtoRule()
                    BarButton(.chevronDown, .hideControls, iconSize: IconSize.mark) {}
                })
        },
        Option(id: "p2", title: "Times under the line", detail: "A thin line, with the time played and the time left under each end.") {
            AnyView(
                ProtoBar {
                    playControls
                    VStack(spacing: 3) {
                        ProtoTrack(value: Sound.played, height: 4)
                        HStack {
                            Text(verbatim: "1:54")
                            Spacer()
                            Text(verbatim: "-1:24")
                        }
                        .font(.caption2).monospacedDigit().foregroundStyle(DesignColor.textSecondary)
                    }
                    .frame(width: 260)
                    .padding(.horizontal, Spacing.step12)
                    .offset(y: 4)
                    speed
                    ProtoRule()
                    BarButton(.chevronDown, .hideControls, iconSize: IconSize.mark) {}
                })
        },
        Option(id: "p3", title: "Name and line, like Music", detail: "The recording's name and when it was made, with the line under them.") {
            AnyView(
                ProtoBar {
                    playControls
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(verbatim: "Walk along the cliffs").fontWeight(.semibold)
                            Spacer()
                            ProtoReading(text: "1:54 / 3:18")
                        }
                        ProtoTrack(value: Sound.played, height: 3)
                    }
                    .frame(width: 280)
                    .padding(.horizontal, Spacing.step12)
                    speed
                    ProtoRule()
                    BarButton(.chevronDown, .hideControls, iconSize: IconSize.mark) {}
                })
        },
        Option(id: "p4", title: "Waveform, compact", detail: "Play and the waveform only; skip and speed go into More.") {
            AnyView(
                ProtoBar {
                    BarButton(.pause, .play, role: .main, iconSize: IconSize.glyph) {}
                    MiniWaveform().frame(width: 200).padding(.horizontal, Spacing.step8)
                    ProtoReading(text: "1:54 / 3:18").padding(.trailing, Spacing.step4)
                    BarMore { Button("Back 15 Seconds") {}; Button("Forward 15 Seconds") {}; Button("Speed") {} }
                    ProtoRule()
                    BarButton(.chevronDown, .hideControls, iconSize: IconSize.mark) {}
                })
        },
    ]

    private static var playControls: some View {
        Group {
            BarButton(.skipBack, .skipBack) {}
            BarButton(.pause, .play, role: .main, iconSize: IconSize.glyph) {}
            BarButton(.skipForward, .skipForward) {}
        }
    }

    private static var speed: some View {
        BarValue(Text(verbatim: "1×"), .speed) {}
    }

    // MARK: Selection bar

    static let selection: [Option] = [
        Option(id: "s0", title: "Today", detail: "The count, a rule, Move to Library as a pill, the icons, a rule, Close.", isToday: true) {
            AnyView(RealBar(kind: .selection))
        },
        Option(id: "s1", title: "Square button, closer Close", detail: "The word button with corners of 8, and 2 instead of 10 between the rule and Close.") {
            AnyView(selectionBar(radius: Radius.row, prominent: false))
        },
        Option(id: "s2", title: "Square button in the accent", detail: "The same, with the word button filled in the accent so the main action stands out.") {
            AnyView(selectionBar(radius: Radius.row, prominent: true))
        },
        Option(id: "s3", title: "Squarer still", detail: "Corners of 6, like a text field, and the same closer Close.") {
            AnyView(selectionBar(radius: Radius.input, prominent: false))
        },
    ]

    private static func selectionBar(radius: CGFloat, prominent: Bool) -> some View {
        ProtoBar {
            Text(verbatim: "3 Items Selected").fontWeight(.semibold)
                .padding(.leading, Spacing.step12).padding(.trailing, Spacing.step6)
            BarRule()
            SquareWordButton(word: "Move to Library", symbol: .library, radius: radius, prominent: prominent)
                .padding(.trailing, Spacing.step4)
            BarButton(.addTag) {}
            BarButton(.addToCollection) {}
            BarButton(.archive) {}
            BarButton(.moveToBin) {}
            ProtoRule(leading: Spacing.step8, trailing: 0)
            BarButton(.close, .deselectAll, iconSize: IconSize.selectionClose) {}
        }
    }

    // MARK: Progress and context

    static let progress: [Option] = [
        Option(id: "g1", title: "A long delete, as a bar", detail: "Today a sheet covers the window until the delete ends. As a bar you can keep reading meanwhile.") {
            AnyView(
                ProtoBar {
                    SymbolIcon(.bin, size: IconSize.button).frame(width: 32)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(verbatim: "Deleting items").fontWeight(.semibold)
                            Spacer()
                            ProtoReading(text: "120 of 480")
                        }
                        ProtoTrack(value: 0.25, height: 3)
                    }
                    .frame(width: 240)
                    .padding(.horizontal, Spacing.step8)
                    ProtoRule()
                    SquareWordButton(word: "Stop", symbol: .close)
                })
        },
        Option(id: "g2", title: "Catching up, on Home", detail: "Today the first catch-up shows only in the status popover. A quiet bar says why lists are still filling.") {
            AnyView(
                ProtoBar {
                    SymbolIcon(.sync, size: IconSize.button).frame(width: 32)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(verbatim: "Catching up with your Marfa").fontWeight(.semibold)
                            Spacer(minLength: 12)
                            ProtoReading(text: "1,240 of 4,812")
                        }
                        ProtoTrack(value: 0.26, height: 3)
                    }
                    .frame(width: 300)
                    .padding(.horizontal, Spacing.step8)
                    ProtoRule()
                    BarButton(.chevronDown, .hideControls, iconSize: IconSize.mark) {}
                })
        },
        Option(id: "g3", title: "Adding files, in the background", detail: "Today the Add Files dialog stays until every file is in. The bar lets it close and carry on.") {
            AnyView(
                ProtoBar {
                    ProtoRing(value: 0.66).frame(width: 32)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: "Adding 3 files").fontWeight(.semibold)
                        ProtoReading(text: "harbour.heic, 2 of 3")
                    }
                    .padding(.horizontal, Spacing.step8)
                    ProtoRule()
                    SquareWordButton(word: "Show", symbol: .upload)
                })
        },
        Option(id: "g4", title: "A bulk action in the selection bar", detail: "While 48 items move, the selection bar shows how far it has got instead of its actions.") {
            AnyView(
                ProtoBar {
                    Text(verbatim: "Moving 48 items to Library").fontWeight(.semibold).padding(.leading, Spacing.step12)
                    ProtoTrack(value: 0.6, height: 3).frame(width: 140).padding(.horizontal, Spacing.step12)
                    ProtoReading(text: "29 of 48")
                    ProtoRule(leading: Spacing.step8, trailing: 0)
                    BarButton(.close, .cancel, iconSize: IconSize.selectionClose) {}
                })
        },
        Option(id: "g5", title: "Where you are in a PDF", detail: "The PDF bar gains a line of how far through the pages you are.") {
            AnyView(
                ProtoBar {
                    BarButton(.chevronUp, .previousPage, iconSize: IconSize.smallButton) {}
                    BarValue(Text(verbatim: "Page 4 of 12"), .page) {}
                    BarButton(.chevronDown, .nextPage, iconSize: IconSize.smallButton) {}
                    ProtoTrack(value: 4.0 / 12, height: 3).frame(width: 90).padding(.horizontal, Spacing.step8)
                    BarButton(.minus, .zoomOut, iconSize: IconSize.smallButton) {}
                    BarValue(Text(verbatim: "100%"), .zoom) {}
                    BarButton(.plus, .zoomIn, iconSize: IconSize.smallButton) {}
                })
        },
        Option(id: "g6", title: "Any of these, folded", detail: "A ring alone in the corner; click it to open the bar again.", placement: .corner) {
            AnyView(
                ProtoFolded(inset: Spacing.step6) {
                    ProtoRing(value: 0.26, size: 18, line: 2)
                    ProtoReading(text: "26%").padding(.horizontal, Spacing.step6)
                })
        },
    ]
}

/// The player's folded bar today.
struct RealFoldedPlayer: View {
    @State private var folded = true
    var body: some View {
        BottomBar(isFolded: $folded) {
            EmptyView()
        } folded: {
            BarButton(.pause, .play, role: .main, iconSize: IconSize.mark) {}
            BarReading(Text(verbatim: "1:54"))
        }
    }
}

/// The player's open bar today, as `PlayBar` in BrowserShell draws it.
struct RealPlayer: View {
    @State private var folded = false
    @State private var time = 114.0
    var body: some View {
        BottomBar(isFolded: $folded) {
            BarButton(.skipBack, .skipBack) {}
            BarButton(.pause, .play, role: .main, iconSize: IconSize.glyph) {}
            BarButton(.skipForward, .skipForward) {}
            BarReading(Text(verbatim: "1:54"))
            Slider(value: $time, in: 0...198)
                .controlSize(.small)
                .tint(DesignColor.textSecondary)
                .frame(width: PartSize.scrubber)
            BarReading(Text(verbatim: "3:18"))
            BarValue(Text(verbatim: "1×"), .speed) {}
        } folded: {
            BarButton(.pause, .play, role: .main, iconSize: IconSize.mark) {}
            BarReading(Text(verbatim: "1:54"))
        }
    }
}

/// One option: its name, what differs, how wide the bar is, and the bar over a page.
struct OptionCard: View {
    let option: Option
    @State private var width: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if option.isToday {
                    Text(verbatim: "Today").font(.caption.weight(.bold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.orange.opacity(0.25), in: Capsule())
                }
                Text(option.isToday ? "" : option.title).font(.headline)
                Spacer()
                Text(verbatim: "\(Int(width.rounded())) pt wide").font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            Text(option.detail)
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(height: 34, alignment: .topLeading)
            page
                .frame(height: 190)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(DesignColor.line) }
        }
    }

    @ViewBuilder private var page: some View {
        let bar = option.bar().onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        switch option.placement {
        case .centre:
            PageUnderBar().bottomBar { bar }
        case .corner:
            PageUnderBar().overlay(alignment: .bottomTrailing) { bar.padding(Spacing.step16) }
        }
    }
}

/// A page of options.
struct OptionsPage: View {
    let page: Page

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(page.summary).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 20), GridItem(.flexible(), spacing: 20)], spacing: 20) {
                    ForEach(Options.of(page)) { OptionCard(option: $0) }
                }
            }
            .padding(20)
        }
    }
}
