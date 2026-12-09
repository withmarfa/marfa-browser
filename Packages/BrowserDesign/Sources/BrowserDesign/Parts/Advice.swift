import SwiftUI

extension PartSize {
    /// The least height of advice on an item.
    public static let advice: CGFloat = 36
}

/// Advice on an item: a fact about the item that cannot be dismissed, such as a connector keeping it.
///
/// It is a filled row with rounded corners, at least 36 high: an icon, info unless the fact has one of its own, then
/// the words 8 after it, both in the quiet gray, 12 in from each side. The words wrap. Put it at the top of a page's
/// column, 24 above the item's title, or under a heading.
public struct Advice: View {
    private let text: Text
    private let symbol: Symbol

    /// Creates advice.
    ///
    /// - Parameters:
    ///   - text: The fact.
    ///   - symbol: Its icon, such as ``Symbol/sync`` for an item still on its way.
    public init(_ text: Text, symbol: Symbol = .info) {
        self.text = text
        self.symbol = symbol
    }

    public var body: some View {
        HStack(spacing: Spacing.step8) {
            SymbolIcon(symbol, size: IconSize.glyph)
            text
                .fixedSize(horizontal: false, vertical: true)
        }
        .textStyle(.body)
        .foregroundStyle(DesignColor.textSecondary)
        .padding(.vertical, Spacing.step6)
        .padding(.horizontal, Spacing.textEdge)
        .frame(maxWidth: .infinity, alignment: .leading)
        .scaledFrame(minHeight: PartSize.advice, alignment: .leading)
        .background(DesignColor.controlFill, in: .rect(cornerRadius: Radius.row))
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
struct AdviceGallery: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step24) {
            Advice(Text(verbatim: "Raindrop.io will overwrite changes made here."))
            Advice(Text(verbatim: "It opens here when it arrives."), symbol: .sync)
            Advice(Text(verbatim: "A connector keeps this item, so it’s meant to be read only. You can still edit it."))
                .scaledFrame(width: PartSize.foldedList)
        }
        .frame(width: PageWidth.reading.rawValue)
        .padding(Spacing.pageMargin)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") {
    AdviceGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    AdviceGallery().preferredColorScheme(.dark)
}
#endif
