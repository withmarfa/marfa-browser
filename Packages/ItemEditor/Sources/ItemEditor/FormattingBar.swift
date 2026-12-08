import BrowserCore
import BrowserDesign
import SwiftUI

/// The bar at the bottom of an item while it is edited: the paragraph style, marks, lists and blocks.
///
/// It is the bottom bar, so it has the audio player's height, insets, buttons and gaps, and it folds to the formatting
/// icon. Folding it hides the formatting bar in the app's settings, for every item.
struct FormattingBar: View {
    let controller: EditorPageController
    let preferences: AppPreferences

    var body: some View {
        FormattingControls(
            caret: controller.caret.state,
            isFolded: Binding(
                get: { !preferences.showsFormattingBar }, set: { preferences.showsFormattingBar = !$0 }),
            format: { controller.format($0) },
            link: { controller.link($0) },
            normalizedAddress: { await controller.normalizedAddress($0) })
    }
}

/// What the formatting bar draws, apart from the page it acts on.
///
/// A bar too narrow for all of it gives the blocks to More first, then the lists and the less used marks, keeping the
/// style, Bold, Italic and Link.
struct FormattingControls: View {
    let caret: CaretState
    @Binding var isFolded: Bool
    let format: @MainActor (Format) -> Void
    let link: @MainActor (String?) -> Void
    let normalizedAddress: @MainActor (String) async -> String?

    @State private var askingForAddress = false
    @State private var address = ""
    @State private var addressWasRefused = false

    var body: some View {
        BottomBar(isFolded: $isFolded, hideName: Self.hideName, showName: Self.showName) {
            styleMenu
            BarGap(width: Spacing.step4)
            buttons(Format.marks)
            BarGap(width: Spacing.step4)
            buttons(Format.lists)
            BarGap(width: Spacing.step4)
            buttons(Format.blocks)
        } narrow: {
            BarForm {
                styleMenu
                BarGap(width: Spacing.step4)
                buttons(Format.marks)
                BarGap(width: Spacing.step4)
                buttons(Format.lists)
                BarGap(width: Spacing.step4)
                BarMore { choices(Format.blocks) }
            }
            BarForm {
                styleMenu
                BarGap(width: Spacing.step4)
                buttons(Format.kept)
                BarGap(width: Spacing.step4)
                BarMore { choices(Format.marks.filter { !Format.kept.contains($0) } + Format.lists + Format.blocks) }
            }
        } folded: {
            // The arrow after it opens the bar too, and is the one assistive apps read.
            BarButton(.textSize, name: Self.showName, iconSize: IconSize.smallButton) { isFolded = false }
                .accessibilityHidden(true)
        }
    }

    static let hideName = Text("Hide Formatting Bar", bundle: .module)
    static let showName = Text("Show Formatting Bar", bundle: .module)

    private var currentStyle: String {
        Format.styles.first { $0.isActive(in: caret) }?.title ?? Format.body.title
    }

    private var styleMenu: some View {
        BarMenuValue(
            Text(currentStyle), values: Format.styles.map { Text($0.title) },
            name: Text("Paragraph Style", bundle: .module)
        ) {
            choices(Format.styles)
        }
    }

    private func buttons(_ formats: [Format]) -> some View {
        ForEach(formats, id: \.self) { format in
            if format == .link { linkButton } else { button(format) }
        }
    }

    private func button(_ format: Format) -> some View {
        BarButton(
            format.barSymbol, name: Text(format.title), isOn: format.isActive(in: caret), iconSize: format.iconSize
        ) {
            self.format(format)
        }
        .disabled(!format.isEnabled(in: caret))
    }

    /// The formats in the Mac's menu, each ticked where the caret sits in it.
    private func choices(_ formats: [Format]) -> some View {
        ForEach(formats, id: \.self) { format in
            Toggle(isOn: Binding(get: { format.isActive(in: caret) }, set: { _ in choose(format) })) {
                Text(format.title)
            }
            .disabled(format != .link && !format.isEnabled(in: caret))
        }
    }

    private func choose(_ format: Format) {
        if format == .link { toggleLink() } else { self.format(format) }
    }

    private var linkButton: some View {
        BarButton(
            Format.link.barSymbol, name: Text(Format.link.title), isOn: Format.link.isActive(in: caret),
            iconSize: Format.link.iconSize, action: toggleLink
        )
        .popover(isPresented: $askingForAddress) {
            VStack(alignment: .leading, spacing: Spacing.step8) {
                TextField(String(localized: "Address", bundle: .module), text: $address)
                    .frame(width: ControlWidth.text)
                    .onSubmit(addLink)
                if addressWasRefused {
                    Text("That isn’t an address the editor can link to.", bundle: .module)
                        .textStyle(.callout)
                        .foregroundStyle(DesignColor.textSecondary)
                }
                HStack {
                    Spacer()
                    Button(String(localized: "Add Link", bundle: .module), action: addLink)
                        .keyboardShortcut(.defaultAction)
                        .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(Spacing.step12)
        }
    }

    private func toggleLink() {
        if Format.link.isActive(in: caret) {
            link(nil)
        } else {
            address = ""
            addressWasRefused = false
            askingForAddress = true
        }
    }

    private func addLink() {
        Task {
            if let normalized = await normalizedAddress(address) {
                link(normalized)
                askingForAddress = false
            } else {
                addressWasRefused = true
            }
        }
    }
}

extension Format {
    /// The marks a bar keeps when it is at its narrowest.
    static let kept: [Format] = [.bold, .italic, .link]

    /// The icon of the format's button.
    var barSymbol: Symbol {
        switch self {
        case .body: .textFormat
        case .title, .heading, .subheading: .textSize
        case .bold: .bold
        case .italic: .italic
        case .strikethrough: .strikethrough
        case .highlight: .highlighter
        case .code: .code
        case .link: .link
        case .bulletList: .list
        case .orderedList: .numberedList
        case .checklist: .checklist
        case .quote: .quote
        case .codeBlock: .codeBlock
        case .table: .table
        }
    }

    /// The size the design draws the format's icon at.
    var iconSize: CGFloat {
        switch self {
        case .bold, .italic: IconSize.formatting
        default: IconSize.formattingSymbol
        }
    }
}
