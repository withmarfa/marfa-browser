import BrowserDesign
import SwiftUI

/// Which of the app's bottom bars a card shows. All of them are the one `BottomBar` part.
enum BarKind: String, CaseIterable, Identifiable {
    case formatting = "Formatting bar"
    case folded = "Formatting bar, folded"
    case player = "Audio player"
    case selection = "Selection bar"

    var id: Self { self }
}

/// The formatting bar's controls, as `FormattingControls` in ItemEditor draws them, with nothing to act on.
@MainActor enum FormattingParts {
    struct Mark: Identifiable {
        let symbol: Symbol
        let name: String
        let size: CGFloat
        var id: String { name }
    }

    static let marks: [Mark] = [
        Mark(symbol: .bold, name: "Bold", size: IconSize.glyph),
        Mark(symbol: .italic, name: "Italic", size: IconSize.glyph),
        Mark(symbol: .strikethrough, name: "Strikethrough", size: IconSize.button),
        Mark(symbol: .highlighter, name: "Highlight", size: IconSize.formatting),
        Mark(symbol: .code, name: "Code", size: IconSize.button),
        Mark(symbol: .link, name: "Link", size: IconSize.formatting),
    ]
    static let lists: [Mark] = [
        Mark(symbol: .list, name: "Bulleted List", size: IconSize.formatting),
        Mark(symbol: .numberedList, name: "Numbered List", size: IconSize.formatting),
        Mark(symbol: .checklist, name: "Checklist", size: IconSize.formatting),
    ]
    static let blocks: [Mark] = [
        Mark(symbol: .quote, name: "Quote", size: IconSize.formatting),
        Mark(symbol: .codeBlock, name: "Code Block", size: IconSize.formatting),
        Mark(symbol: .table, name: "Table", size: IconSize.formatting),
    ]
    static let styles = ["Body", "Title", "Heading", "Subheading"]

    static var styleMenu: some View {
        BarMenuValue(Text(verbatim: "Body"), values: styles.map { Text(verbatim: $0) }, name: Text(verbatim: "Paragraph Style")) {
            ForEach(styles, id: \.self) { style in
                Toggle(style, isOn: .constant(style == "Body"))
            }
        }
    }

    static func buttons(_ marks: [Mark], on: Set<String> = []) -> some View {
        ForEach(marks) { mark in
            BarButton(mark.symbol, name: Text(verbatim: mark.name), isOn: on.contains(mark.name), iconSize: mark.size) {}
        }
    }
}

/// The real bar of each kind, built on the app's own `BottomBar`.
struct RealBar: View {
    let kind: BarKind
    @State private var formattingFolded = false
    @State private var foldedFolded = true
    @State private var playerFolded = false

    var body: some View {
        switch kind {
        case .formatting: formatting(folded: $formattingFolded)
        case .folded: formatting(folded: $foldedFolded)
        case .player: player
        case .selection: selection
        }
    }

    private func formatting(folded: Binding<Bool>) -> some View {
        BottomBar(
            isFolded: folded, hideName: Text(verbatim: "Hide Formatting Bar"), showName: Text(verbatim: "Show Formatting Bar")
        ) {
            FormattingParts.styleMenu
            BarGap()
            FormattingParts.buttons(FormattingParts.marks, on: ["Bold"])
            BarGap()
            FormattingParts.buttons(FormattingParts.lists)
            BarGap()
            FormattingParts.buttons(FormattingParts.blocks)
        } folded: {
            BarButton(.textSize, name: Text(verbatim: "Show Formatting Bar"), iconSize: IconSize.smallButton) {
                folded.wrappedValue = false
            }
        }
    }

    private var player: some View {
        BottomBar(isFolded: $playerFolded) {
            BarButton(.skipBack, .skipBack) {}
            BarButton(.play, .play, role: .main, iconSize: IconSize.glyph) {}
            BarButton(.skipForward, .skipForward) {}
            BarReading(Text(verbatim: "1:54"))
            BarReading(Text(verbatim: "3:18"))
            BarValue(Text(verbatim: "1×"), .speed) {}
        } folded: {
            BarButton(.play, .play, role: .main, iconSize: IconSize.mark) {}
        }
    }

    private var selection: some View {
        SelectionBar(
            count: 3,
            actions: [
                SelectionAction(.moveToLibrary, showsWord: true) {},
                SelectionAction(.addTag) {},
                SelectionAction(.addToCollection) {},
                SelectionAction(.archive) {},
                SelectionAction(.moveToBin) {},
            ],
            onDeselect: {})
    }
}

/// The bar split into groups, each its own piece of glass in one container, so pieces that sit close merge.
struct IslandBar: View {
    let kind: BarKind
    let glass: Glass
    let spacing: CGFloat

    var body: some View {
        GlassEffectContainer(spacing: spacing) {
            HStack(spacing: Spacing.step8) {
                switch kind {
                case .formatting, .folded:
                    island { FormattingParts.styleMenu }
                    island { FormattingParts.buttons(FormattingParts.marks, on: ["Bold"]) }
                    island { FormattingParts.buttons(FormattingParts.lists) }
                    island { FormattingParts.buttons(FormattingParts.blocks) }
                    island { BarButton(.chevronDown, name: Text(verbatim: "Hide Formatting Bar"), iconSize: IconSize.mark) {} }
                case .player:
                    island {
                        BarButton(.skipBack, .skipBack) {}
                        BarButton(.play, .play, role: .main, iconSize: IconSize.glyph) {}
                        BarButton(.skipForward, .skipForward) {}
                    }
                    island {
                        BarReading(Text(verbatim: "1:54"))
                        BarReading(Text(verbatim: "3:18"))
                    }
                    island { BarValue(Text(verbatim: "1×"), .speed) {} }
                    island { BarButton(.chevronDown, .hideControls, iconSize: IconSize.mark) {} }
                case .selection:
                    island {
                        Text(verbatim: "3 Items Selected").fontWeight(.semibold).padding(.horizontal, Spacing.step8)
                        BarWordButton(.moveToLibrary, symbol: .library) {}
                    }
                    island {
                        BarButton(.addTag) {}
                        BarButton(.addToCollection) {}
                        BarButton(.archive) {}
                        BarButton(.moveToBin) {}
                    }
                }
            }
        }
        .textStyle(.body)
        .foregroundStyle(DesignColor.text)
        .lineLimit(1)
        .fixedSize()
    }

    private func island(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: Spacing.tight) { content() }
            .padding(.horizontal, Spacing.step6)
            .frame(height: PartSize.bottomBar)
            .glassEffect(glass, in: Capsule())
    }
}
