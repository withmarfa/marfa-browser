import SwiftUI

/// The search field in the middle of the bar: 28 high, a magnifying glass, and "Search" until something is typed.
///
/// It is raised off the desk with a hairline edge, and takes the accent's ring while it has the keyboard. Escape
/// empties it and gives the keyboard back to the page.
public struct BarSearchField: View {
    @Binding private var text: String
    private let focusRequests: Int
    private let onSubmit: @MainActor () -> Void
    @FocusState private var isFocused: Bool
    @Environment(\.barIsOnDeepTint) private var isOnDeepTint

    /// Creates the field.
    ///
    /// - Parameters:
    ///   - text: What is typed.
    ///   - focusRequests: Asks the field to take the keyboard each time it changes.
    ///   - onSubmit: What Return does.
    public init(text: Binding<String>, focusRequests: Int = 0, onSubmit: @escaping @MainActor () -> Void) {
        _text = text
        self.focusRequests = focusRequests
        self.onSubmit = onSubmit
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.field)
        HStack(spacing: Spacing.fieldInset) {
            SymbolIcon(.search, size: IconSize.barNavigation)
                .foregroundStyle(DesignColor.textTertiary)
            TextField(text: $text, prompt: Text(Words.search).foregroundStyle(DesignColor.textTertiary)) {
                Text(Words.search)
            }
            .textFieldStyle(.plain)
            .focused($isFocused)
            .onSubmit { onSubmit() }
            .onExitCommand {
                text = ""
                isFocused = false
            }
            if !text.isEmpty {
                Button {
                    text = ""
                    isFocused = true
                } label: {
                    SymbolIcon(.clear, size: IconSize.smallButton)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(DesignColor.textTertiary)
                .help(Text(Words.clear))
                .accessibilityLabel(Text(Words.clear))
            }
        }
        .padding(.horizontal, Spacing.fieldInset)
        .frame(maxWidth: .infinity)
        .frame(height: PartSize.control)
        .background(isOnDeepTint ? DeepBarInk.raised : DesignColor.raised, in: shape)
        .overlay {
            RoundedRectangle(cornerRadius: Radius.field + Spacing.hairline)
                .inset(by: -Spacing.hairline)
                .strokeBorder(
                    isFocused
                        ? AnyShapeStyle(.tint)
                        : AnyShapeStyle(isOnDeepTint ? DeepBarInk.lineStrong : DesignColor.lineStrong),
                    lineWidth: Spacing.hairline)
        }
        .overlay {
            if isFocused {
                RoundedRectangle(cornerRadius: Radius.field + Spacing.focusGlow)
                    .inset(by: -Spacing.focusGlow)
                    .strokeBorder(.accentTint, lineWidth: Spacing.focusGlow - Spacing.hairline)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(shape)
        .barFade()
        .onTapGesture { isFocused = true }
        .onChange(of: focusRequests) { isFocused = true }
    }
}
