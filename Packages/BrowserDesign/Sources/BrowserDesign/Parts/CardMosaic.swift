import SwiftUI

/// A collection's preview on its card: up to four of its items, two by two, 2 apart, filling the card's preview.
///
/// Each tile is an item's picture, a white tile with a hairline for an item that is text, or the fill of the item's
/// type. A place with no item takes the plain fill. A collection with no items shows no mosaic: its card keeps its own
/// plain fill. Put it in an ``ItemCard``'s `preview`.
public struct CardMosaic: View {
    /// What one tile shows.
    public enum Tile {
        /// The item's picture, filling the tile.
        case picture(Image)
        /// An item that is text.
        case text
        /// An item with no picture, in its type's fill, such as ``TypeFamily/fill``.
        case fill(Color)
    }

    /// The most tiles a mosaic shows.
    public static let most = 4

    private let tiles: [Tile]

    /// Creates a mosaic of the first ``most`` of `tiles`.
    public init(_ tiles: [Tile]) {
        self.tiles = Array(tiles.prefix(Self.most))
    }

    public var body: some View {
        VStack(spacing: Spacing.tight) {
            HStack(spacing: Spacing.tight) {
                tile(0)
                tile(1)
            }
            HStack(spacing: Spacing.tight) {
                tile(2)
                tile(3)
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private func tile(_ index: Int) -> some View {
        let shape = Rectangle()
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                switch tiles.indices.contains(index) ? tiles[index] : nil {
                case .picture(let image): image.resizable().scaledToFill()
                case .text:
                    DesignColor.raised.overlay { shape.strokeBorder(DesignColor.line, lineWidth: Spacing.hairline) }
                case .fill(let color): color
                case nil: DesignColor.controlFill
                }
            }
            .clipShape(shape)
    }
}

#if DEBUG
struct CardMosaicGallery: View {
    var body: some View {
        HStack(alignment: .top, spacing: Spacing.pageMargin) {
            card(
                "Lisbon, May 2027", count: 23,
                [
                    .fill(TypeFamily.of(type: "core.file.image").fill), .text,
                    .fill(TypeFamily.of(type: "core.bookmark").fill),
                    .fill(TypeFamily.of(type: "core.task").fill),
                ])
            card("Reading list", count: 2, [.text, .fill(TypeFamily.of(type: "core.bookmark").fill)])
            card("Balcony", count: 0, [])
        }
        .frame(width: 720)
        .padding(Spacing.step24)
        .background(DesignColor.sheet)
    }

    private func card(_ name: String, count: Int, _ tiles: [CardMosaic.Tile]) -> some View {
        ItemCard(Text(verbatim: name), fill: TypeFamily.of(type: "core.collection").fill) {
            if !tiles.isEmpty { CardMosaic(tiles) }
        } icon: {
            TypeIcon("lucide:layers", family: .of(type: "core.collection"), size: PartSize.smallIcon)
        } meta: {
            Text(Words.itemCount(count))
            Text(verbatim: "09:14")
        }
    }
}

#Preview("Light") {
    CardMosaicGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    CardMosaicGallery().preferredColorScheme(.dark)
}
#endif
