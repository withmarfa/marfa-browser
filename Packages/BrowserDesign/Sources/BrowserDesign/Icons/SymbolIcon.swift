import SwiftUI

/// One of the app's symbols at one of the design's icon sizes, in a square box.
///
/// The design gives an icon's size as the height of the box a symbol of regular weight sits in: 16 in rows, menus
/// and buttons, 14 in the sidebar and the panel, 10 for a chevron. The symbol's font size is 13/16 of it, which is
/// the body size for an icon of 16.
public struct SymbolIcon: View {
    private let symbol: Symbol
    private let size: CGFloat
    private let box: CGFloat

    /// Creates an icon.
    ///
    /// - Parameters:
    ///   - symbol: The symbol.
    ///   - size: The design's icon size.
    ///   - box: The side of the square the icon sits in, when it is larger than the icon.
    public init(_ symbol: Symbol, size: CGFloat = PartSize.icon, box: CGFloat? = nil) {
        self.symbol = symbol
        self.size = size
        self.box = box ?? size
    }

    public var body: some View {
        Image(symbol: symbol)
            .font(.system(size: SymbolIcon.fontSize(forIconSize: size)))
            .frame(width: box, height: box)
            .accessibilityHidden(true)
    }

    static func fontSize(forIconSize size: CGFloat) -> CGFloat {
        size * 13 / 16
    }
}
