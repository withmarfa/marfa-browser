import SwiftUI

/// Search in the system's toolbar: a magnifying glass that opens the palette on items.
///
/// It takes no typing, as the Standard bar's field takes none.
public struct BarSearchToggle: View {
    private let open: @MainActor () -> Void

    /// Creates the search.
    ///
    /// - Parameter open: Opens the palette on items.
    public init(open: @escaping @MainActor () -> Void) {
        self.open = open
    }

    public var body: some View {
        Button(action: open) {
            Label(Words.search, symbol: .search)
        }
        .help(Text(Words.searchItems))
        .accessibilityLabel(Text(Words.searchItems))
    }
}
