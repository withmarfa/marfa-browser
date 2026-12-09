import SwiftUI

/// The search field in the middle of the bar: ``PartSize/control`` high, a magnifying glass, and "Search".
///
/// It takes no typing. A click opens the palette on items, where the words are typed, so the field never holds any.
/// It is raised off the desk with a hairline edge, and reads to assistive apps as the button it is.
public struct BarSearchField: View {
    private let open: @MainActor () -> Void
    @Environment(\.barIsOnDeepTint) private var isOnDeepTint

    /// Creates the field.
    ///
    /// - Parameter open: Opens the palette on items.
    public init(open: @escaping @MainActor () -> Void) {
        self.open = open
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.field)
        Button(action: open) {
            HStack(spacing: Spacing.fieldInset) {
                SymbolIcon(.search, size: IconSize.barNavigation)
                Text(Words.search).lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(DesignColor.textTertiary)
            .padding(.horizontal, Spacing.fieldInset)
            .frame(maxWidth: .infinity)
            .scaledFrame(height: PartSize.control)
            .background(isOnDeepTint ? DeepBarInk.raised : DesignColor.raised, in: shape)
            .overlay {
                RoundedRectangle(cornerRadius: Radius.field + Spacing.hairline)
                    .inset(by: -Spacing.hairline)
                    .strokeBorder(
                        isOnDeepTint ? DeepBarInk.lineStrong : DesignColor.lineStrong, lineWidth: Spacing.hairline)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .barFade()
        .accessibilityLabel(Text(Words.searchItems))
    }
}
