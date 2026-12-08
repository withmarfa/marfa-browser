import AppKit

extension AccentChoice {
    /// The accent as AppKit draws it, which follows the Mac's own accent for ``system``.
    ///
    /// The settings window draws its swatches from it, and the editor its highlight when the highlight is the accent.
    public var nsColor: NSColor {
        switch self {
        case .system: .controlAccentColor
        case .purple: .systemPurple
        case .pink: .systemPink
        case .red: .systemRed
        case .orange: .systemOrange
        case .yellow: .systemYellow
        case .green: .systemGreen
        case .graphite: .systemGray
        case .custom(let value): NSColor(srgbRed: value.red, green: value.green, blue: value.blue, alpha: 1)
        }
    }
}
