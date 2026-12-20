import AppKit
import BrowserCore
import BrowserDesign
import Foundation
import Observation
import SwiftUI

/// What the editor page draws of an item's heading apart from its title, and how.
///
/// The page draws the heading above the item's text, so the two scroll as one. It copies no size and no color by hand:
/// each one here is a design token, sent with the heading as the highlight's color is sent with the settings.
struct EditorHeading: Equatable, Sendable {
    /// Whether the heading has a title, which an item whose type has no title field does not.
    var hasTitle = true
    /// What the title's field shows while the title is empty.
    var placeholder: String
    var lines: ItemHeadingLines
    /// The room above the title: the page's own, or none under the advice that sits above the page.
    var topInset: Double
    var checksSpelling: Bool
    /// The interface's text size, which the line and the link follow, as they do in ``ItemHeading``.
    ///
    /// The title is the item's own words, so it keeps the design's size, as the item's text does.
    var textSize: CGFloat = TextStyle.baseSize

    /// The heading as the page's `setHeading` takes it.
    @MainActor var page: [String: Any] {
        [
            "title": hasTitle,
            "placeholder": placeholder,
            "line": lines.line ?? NSNull(),
            "link": lines.link.map { ["href": $0.url.absoluteString, "shown": $0.shown] } ?? NSNull(),
            "topInset": topInset,
            "checksSpelling": checksSpelling,
            "look": Self.look(textSize: textSize),
        ]
    }

    /// How `ItemHeading` draws a heading, in the page's terms.
    ///
    /// The title is in Large Title, the line in Callout 6 under it, and the link in Body 16 under that, its icon 8
    /// before its address. The line, the link and its icon follow `textSize`.
    @MainActor private static func look(textSize: CGFloat) -> [String: Any] {
        let icon = TextScale.points(IconSize.smallButton, textSize: textSize)
        return [
            "title": style(.largeTitle, textSize: TextStyle.baseSize),
            "line": style(.callout, textSize: textSize).merging(["gap": Double(Spacing.step6)]) { _, new in new },
            "link": style(.body, textSize: textSize).merging([
                "gap": Double(Spacing.step16), "icon": symbol(.link, side: icon) ?? NSNull(),
                "iconSize": Double(icon), "iconGap": Double(Spacing.step8),
            ]) { _, new in new },
            "text": colour(.text),
            "secondary": colour(.secondary),
            "placeholder": colour(.tertiary),
        ]
    }

    private static func style(_ style: TextStyle, textSize: CGFloat) -> [String: Any] {
        let weight: NSFont.Weight =
            switch style.weight {
            case .bold: .bold
            case .semibold: .semibold
            default: .regular
            }
        let size = style.pointSize(textSize: textSize)
        let linePoints = style.linePoints(textSize: textSize)
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        // The font's own height. A line's room beyond it goes only between lines in SwiftUI, which sizes a text to its
        // first line's height rounded up to a whole point, plus the line spacing for each line after it. CSS puts half
        // that room above each line and half under it.
        let own = font.ascender - font.descender + font.leading
        let lead = (linePoints - own) / 2
        return [
            "size": Double(size), "line": Double(linePoints), "lead": Double(lead),
            "foot": Double(linePoints - lead - own.rounded(.up)),
        ]
    }

    private static func colour(_ token: PageWordColor) -> Any {
        guard let light = token.pageColour(in: .aqua), let dark = token.pageColour(in: .darkAqua) else {
            return NSNull()
        }
        return ["light": light, "dark": dark]
    }

    /// An SF Symbol as a picture the page can tint, since a web page has no symbols of its own: black on clear, in a
    /// square of `side` points, as a `data:` address.
    @MainActor static func symbol(_ symbol: Symbol, side: CGFloat) -> String? {
        let configuration = NSImage.SymbolConfiguration(pointSize: side, weight: .regular)
        guard
            let image = NSImage(systemSymbolName: symbol.systemName, accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration)
        else { return nil }
        let scale: CGFloat = 3
        let pixels = Int(side * scale)
        guard
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        // Sized in points before the context is made, which takes its scale from the size; made first, the context
        // draws in pixels and the symbol fills only a corner of the square.
        bitmap.size = NSSize(width: side, height: side)
        guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let fit = min(side / max(image.size.width, 1), side / max(image.size.height, 1), 1)
        let size = NSSize(width: image.size.width * fit, height: image.size.height * fit)
        image.draw(
            in: NSRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = bitmap.representation(using: .png, properties: [:]) else { return nil }
        return "data:image/png;base64," + data.base64EncodedString()
    }
}

/// Where the page's heading stands, which the editor's pane reads, and whether the page has taken in its text.
@MainActor
@Observable
final class EditorHeadingPlace {
    /// Whether the page has drawn the heading with a title, so nothing needs to stand in for it.
    var isDrawn = false
    /// Whether the title is in the page's view, or scrolled out of it.
    var titleIsVisible = true
    /// Whether the page has taken in the text it was given, which a test waits on.
    var textIsShown = false
}
