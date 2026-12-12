import SwiftUI

/// A grey rounded tile that holds a symbol: a plugin, a machine or a program, beside a row's name or a page's title.
///
/// It is 28 square, or 32 with `large` beside a page's title. The symbol is 14, or 16 in the large tile. It is
/// decorative, because the words beside it say what it is.
public struct Tile: View {
    private let symbol: Symbol
    private let isLarge: Bool

    /// - Parameters:
    ///   - symbol: The symbol the tile holds.
    ///   - large: Whether the tile sits beside a page's title, at 32 square.
    public init(_ symbol: Symbol, large: Bool = false) {
        self.symbol = symbol
        self.isLarge = large
    }

    public var body: some View {
        SymbolIcon(symbol, size: isLarge ? PartSize.icon : PartSize.smallIcon)
            .foregroundStyle(DesignColor.textSecondary)
            .scaledFrame(
                width: isLarge ? PartSize.tileLarge : PartSize.rowTile,
                height: isLarge ? PartSize.tileLarge : PartSize.rowTile
            )
            .background(
                DesignColor.controlFill,
                in: .rect(cornerRadius: isLarge ? Radius.row : Radius.field)
            )
            .accessibilityHidden(true)
    }
}

#if DEBUG
struct TileGallery: View {
    var body: some View {
        HStack(alignment: .center, spacing: Spacing.step16) {
            Tile(.plugin)
            Tile(.devices)
            Tile(.server)
            Tile(.gear)
            Tile(.plugin, large: true)
            Tile(.devices, large: true)
        }
        .padding(Spacing.step24)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") {
    TileGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    TileGallery().preferredColorScheme(.dark)
}
#endif
