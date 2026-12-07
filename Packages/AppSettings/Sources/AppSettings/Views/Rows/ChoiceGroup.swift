import BrowserDesign
import SwiftUI

/// A row of drawn choices that is one stop for the keyboard: Tab reaches the group, the arrows move through it, and
/// Space or Return picks what the arrows stopped on.
///
/// Every choice has a name for VoiceOver and a tip. The group tells which one is chosen and draws where the keyboard is.
struct ChoiceGroup<Tile: View>: View {
    let label: String
    let count: Int
    let selected: Int?
    let name: (Int) -> String
    /// Whether the arrows choose a stop as they reach it.
    ///
    /// A stop that is not chosen yet waits for Space or Return, so the arrows only move the keyboard there.
    var choosesOnMove: (Int) -> Bool = { _ in true }
    /// Whether a divider stands before a stop.
    var dividesBefore: (Int) -> Bool = { _ in false }
    let choose: (Int) -> Void
    /// What a click, Space or Return does on a stop, when that is more than ``choose``.
    ///
    /// A stop that opens a panel does it here, so an arrow never does.
    var activate: ((Int) -> Void)?
    @ViewBuilder let tile: (_ index: Int, _ isSelected: Bool, _ hasKeyboard: Bool) -> Tile

    @FocusState private var isFocused: Bool
    @State private var cursor = 0

    var body: some View {
        HStack(spacing: Spacing.step8) {
            ForEach(0..<count, id: \.self) { index in
                if dividesBefore(index) {
                    Rectangle()
                        .fill(DesignColor.line)
                        .frame(width: Spacing.hairline, height: PartSize.icon)
                        .padding(.horizontal, Spacing.step4)
                        .accessibilityHidden(true)
                }
                Button {
                    cursor = index
                    (activate ?? choose)(index)
                } label: {
                    tile(index, selected == index, isFocused && cursor == index)
                }
                .buttonStyle(.plain)
                .focusable(false)
                .help(name(index))
                .accessibilityLabel(name(index))
                .accessibilityAddTraits(selected == index ? .isSelected : [])
            }
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onMoveCommand { direction in
            let step =
                switch direction {
                case .left: -1
                case .right: 1
                default: 0
                }
            guard step != 0 else { return }
            let next = min(max(cursor + step, 0), count - 1)
            cursor = next
            if choosesOnMove(next) { choose(next) }
        }
        .onKeyPress(keys: [.space, .return]) { _ in
            (activate ?? choose)(cursor)
            return .handled
        }
        .onAppear { cursor = selected ?? 0 }
        .onChange(of: selected) { _, value in
            if let value { cursor = value }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// The ring that shows where the keyboard is in a ``ChoiceGroup``, and the one that shows what is chosen.
struct ChoiceRing: ViewModifier {
    let isSelected: Bool
    let hasKeyboard: Bool
    let cornerRadius: CGFloat
    var inset: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .padding(inset)
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius + inset)
                    .strokeBorder(.tint, lineWidth: isSelected ? 2 : 0)
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius + inset + 2)
                    .strokeBorder(.tint.opacity(0.5), lineWidth: hasKeyboard ? 2 : 0)
                    .padding(-2)
            }
    }
}
