import CoreGraphics
import Testing

@testable import BrowserDesign

/// How many cards a gallery shows across, from its width and the interface text size.
@Suite struct GalleryColumnsTests {
    @Test(
        arguments: [
            (width: 1080, textSize: 13, columns: 5),
            (width: 1000, textSize: 13, columns: 5),
            (width: 999, textSize: 13, columns: 4),
            (width: 800, textSize: 13, columns: 4),
            (width: 760, textSize: 13, columns: 3),
            (width: 600, textSize: 13, columns: 3),
            (width: 400, textSize: 13, columns: 2),
            (width: 200, textSize: 13, columns: 1),
            (width: 0, textSize: 13, columns: 1),
            (width: 2400, textSize: 13, columns: 5),
            (width: 1080, textSize: 11, columns: 5),
            (width: 1080, textSize: 18, columns: 4),
            (width: 1080, textSize: 24, columns: 3),
            (width: 600, textSize: 24, columns: 1),
        ] as [(width: CGFloat, textSize: CGFloat, columns: Int)])
    func theColumnsFollowTheWidthAndTheTextSize(width: CGFloat, textSize: CGFloat, columns: Int) {
        #expect(PartSize.galleryColumns(width: width, textSize: textSize) == columns)
    }

    @Test func theCardsAtTheDefaultWidthKeepTheirSize() {
        let width = PageWidth.list.rawValue
        let columns = PartSize.galleryColumns(width: width, textSize: TextStyle.baseSize)
        let card = (width - 2 * Spacing.textEdge - CGFloat(columns - 1) * Spacing.gutter) / CGFloat(columns)
        #expect(columns == PartSize.galleryColumns)
        #expect(card == 192)
    }

    @Test(arguments: Array(stride(from: CGFloat(200), through: 1600, by: 10)))
    func noCardIsNarrowerThanTheLeastWhereTwoOrMoreFit(width: CGFloat) {
        for textSize: CGFloat in [11, 13, 24] {
            let columns = PartSize.galleryColumns(width: width, textSize: textSize)
            guard columns > 1 else { continue }
            let card = (width - 2 * Spacing.textEdge - CGFloat(columns - 1) * Spacing.gutter) / CGFloat(columns)
            #expect(card >= PartSize.galleryCardLeast * max(1, textSize / TextStyle.baseSize))
        }
    }
}
