import SwiftUI

/// The eleven text styles: the Mac's own, at the weights the design gives them, and one for reading.
///
/// All but ``reading`` follow the interface's text size (the `interfaceTextSize` environment value, which Settings
/// sets). At ``baseSize`` they are the system's text styles, so their sizes, line heights and tracking are the
/// system's; ``field`` is title 2 at regular weight, for a field the design draws that way. At any other size each is
/// the system font at its weight, in proportion to ``baseSize``.
///
/// ``reading`` is an item's text, which has a size of its own in the Editor settings.
public enum TextStyle: CaseIterable, Sendable {
    /// An item's title, on its page.
    case largeTitle
    /// A page's title.
    case title1
    /// A heading in an item's text.
    case title2
    /// A field at title 2's size and regular weight, such as the palette's typed words and its placeholder.
    case field
    /// A group on a page.
    case title3
    /// A section in the panel or on Home, and a name in a settings row.
    case headline
    /// Rows, buttons, fields and menus. The default.
    case body
    /// The quiet line: sources, times, tags and group headings.
    case callout
    /// A heading inside a menu or a sidebar. No words of the interface are smaller.
    case subheadline
    /// A card's excerpt: a miniature of an item's text, at the Mac's smallest size. Nothing else uses it.
    case caption
    /// An item's text. The one size that is not the Mac's.
    case reading

    /// The size of ``body`` that the design draws every other style in proportion to.
    public static let baseSize: CGFloat = 13

    /// The style's font at the base text size.
    public var font: Font {
        switch self {
        case .largeTitle: .system(.largeTitle).weight(.bold)
        case .title1: .system(.title).weight(.bold)
        case .title2: .system(.title2).weight(.semibold)
        case .field: .system(.title2).weight(.regular)
        case .title3: .system(.title3).weight(.semibold)
        case .headline: .system(.headline).weight(.semibold)
        case .body: .system(.body)
        case .callout: .system(.callout)
        case .subheadline: .system(.subheadline).weight(.semibold)
        case .caption: .system(.caption)
        case .reading: .system(size: pointSize)
        }
    }

    /// The style's font when the interface's body text is `textSize` points.
    public func font(textSize: CGFloat) -> Font {
        guard textSize != Self.baseSize, self != .reading else { return font }
        return .system(size: pointSize(textSize: textSize), weight: weight)
    }

    /// The style's size in points when the interface's body text is `textSize` points.
    public func pointSize(textSize: CGFloat) -> CGFloat {
        self == .reading ? pointSize : (pointSize * textSize / Self.baseSize).rounded()
    }

    /// The distance between two lines' baselines when the interface's body text is `textSize` points.
    public func linePoints(textSize: CGFloat) -> CGFloat {
        self == .reading ? linePoints : (linePoints * textSize / Self.baseSize).rounded()
    }

    /// The weight the design gives the style.
    public var weight: Font.Weight {
        switch self {
        case .largeTitle, .title1: .bold
        case .title2, .title3, .headline, .subheadline: .semibold
        case .body, .callout, .caption, .field, .reading: .regular
        }
    }

    /// The style's size in points, as the design draws it.
    public var pointSize: CGFloat {
        switch self {
        case .largeTitle: 26
        case .title1: 22
        case .title2, .field: 17
        case .title3, .reading: 15
        case .headline, .body: 13
        case .callout: 12
        case .subheadline: 11
        case .caption: 10
        }
    }

    /// The distance between two lines' baselines in points, as the design draws it.
    public var linePoints: CGFloat {
        switch self {
        case .largeTitle: 32
        case .title1: 26
        case .title2, .field: 22
        case .title3: 20
        case .headline, .body: 16
        case .callout: 15
        case .subheadline: 14
        case .caption: 13
        case .reading: 24
        }
    }

    /// The line height to set, or `nil` where the system's own is the design's.
    public var lineHeight: AttributedString.LineHeight? {
        self == .reading ? .exact(points: linePoints) : nil
    }
}

/// Sets the font and line height of a style at the interface's text size.
private struct TextStyleModifier: ViewModifier {
    let style: TextStyle
    @Environment(\.interfaceTextSize) private var textSize

    func body(content: Content) -> some View {
        content.font(style.font(textSize: textSize)).lineHeight(style.lineHeight)
    }
}

extension View {
    /// Sets the font and line height of text in this view to one of the design's text styles, at the interface's text
    /// size.
    public func textStyle(_ style: TextStyle) -> some View {
        modifier(TextStyleModifier(style: style))
    }
}
