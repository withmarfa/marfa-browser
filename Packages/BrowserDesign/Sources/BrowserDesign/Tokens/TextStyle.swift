import SwiftUI

/// The nine text styles: the Mac's own, at the weights the design gives them, and one for reading.
///
/// Eight of them are the system's text styles, so their sizes, line heights and tracking are the system's. Only
/// ``reading`` sets a size and a line height of its own.
public enum TextStyle: CaseIterable, Sendable {
    /// An item's title, on its page.
    case largeTitle
    /// A page's title.
    case title1
    /// A heading in an item's text.
    case title2
    /// A group on a page.
    case title3
    /// A section in the panel or on Home, and a name in a settings row.
    case headline
    /// Rows, buttons, fields and menus. The default.
    case body
    /// The quiet line: sources, times, tags and group headings.
    case callout
    /// A heading inside a menu or a sidebar. Nothing is smaller.
    case subheadline
    /// An item's text. The one size that is not the Mac's.
    case reading

    /// The style's font.
    public var font: Font {
        switch self {
        case .largeTitle: .system(.largeTitle).weight(.bold)
        case .title1: .system(.title).weight(.bold)
        case .title2: .system(.title2).weight(.semibold)
        case .title3: .system(.title3).weight(.semibold)
        case .headline: .system(.headline).weight(.semibold)
        case .body: .system(.body)
        case .callout: .system(.callout)
        case .subheadline: .system(.subheadline).weight(.semibold)
        case .reading: .system(size: pointSize)
        }
    }

    /// The style's size in points, as the design draws it.
    public var pointSize: CGFloat {
        switch self {
        case .largeTitle: 26
        case .title1: 22
        case .title2: 17
        case .title3, .reading: 15
        case .headline, .body: 13
        case .callout: 12
        case .subheadline: 11
        }
    }

    /// The distance between two lines' baselines in points, as the design draws it.
    public var linePoints: CGFloat {
        switch self {
        case .largeTitle: 32
        case .title1: 26
        case .title2: 22
        case .title3: 20
        case .headline, .body: 16
        case .callout: 15
        case .subheadline: 14
        case .reading: 24
        }
    }

    /// The line height to set, or `nil` where the system's own is the design's.
    public var lineHeight: AttributedString.LineHeight? {
        self == .reading ? .exact(points: linePoints) : nil
    }
}

extension View {
    /// Sets the font and line height of text in this view to one of the design's text styles.
    public func textStyle(_ style: TextStyle) -> some View {
        font(style.font).lineHeight(style.lineHeight)
    }
}
