import AppKit
import SwiftUI

/// The icon IDs Marfa accepts, each resolved to the set that draws it.
///
/// An ID is a prefix and a name, such as `lucide:calendar-days` or `simple-icons:github`. A bare name, with no prefix,
/// belongs to Lucide.
enum MarfaIcon {
    /// The sets an icon ID may name.
    static let sets = [Lucide.set, SimpleIcons.set]

    /// The set an ID names, or `nil` for a prefix no set has.
    static func set(for icon: String) -> IconSet? {
        let id = qualified(icon)
        return sets.first { id.hasPrefix("\($0.prefix):") }
    }

    /// The icon as a template image, or `nil` when no set holds it.
    static func image(for icon: String) -> NSImage? {
        let id = qualified(icon)
        return set(for: id)?.image(for: id)
    }

    /// The icon at a menu's icon size, in `tint` or as a template the menu colors, falling back to the file icon.
    @MainActor static func menuImage(_ icon: String, tint: NSColor?) -> NSImage {
        let id = qualified(icon)
        if let image = set(for: id)?.menuImage(for: id, tint: tint) { return image }
        return Lucide.set.menuImage(for: TypeIcon.fallback, tint: tint) ?? NSImage()
    }

    private static func qualified(_ icon: String) -> String {
        icon.contains(":") ? icon : "\(Lucide.set.prefix):\(icon)"
    }
}

/// A Marfa icon drawn as a template image that takes the foreground style.
struct MarfaIconImage: View {
    private let id: String
    private let size: CGFloat

    /// Creates an icon from an icon ID that resolves, or the file icon when it does not.
    init(_ id: String, size: CGFloat = PartSize.icon) {
        self.id = id
        self.size = size
    }

    var body: some View {
        if let image = MarfaIcon.image(for: id) ?? MarfaIcon.image(for: TypeIcon.fallback) {
            Image(nsImage: image)
                .renderingMode(.template)
                .resizable()
                .scaledFrame(width: size, height: size)
                .accessibilityHidden(true)
        }
    }
}

/// A Marfa icon ID drawn as its icon, or an app symbol when the ID is missing or names no icon this Mac has.
///
/// A plugin's mark is the case this serves: it is a `simple-icons:` or `lucide:` ID, and the symbol is the icon the
/// page shows when the plugin gives none.
// periphery:ignore - used by the Plugins page in the next pull request
public struct MarfaIconView: View {
    private let id: String?
    private let fallback: Symbol
    private let size: CGFloat

    /// Creates an icon.
    ///
    /// - Parameters:
    ///   - id: The icon's ID as Marfa gives it, such as `simple-icons:github`, or `nil` for none.
    ///   - fallback: The symbol drawn when `id` is `nil` or names no icon.
    ///   - size: The side of the icon, as ``SymbolIcon`` takes it.
    // periphery:ignore - used by the Plugins page in the next pull request
    public init(_ id: String?, fallback: Symbol, size: CGFloat = PartSize.icon) {
        self.id = id
        self.fallback = fallback
        self.size = size
    }

    // periphery:ignore - used by the Plugins page in the next pull request
    public var body: some View {
        if let id, MarfaIcon.image(for: id) != nil {
            MarfaIconImage(id, size: size)
        } else {
            SymbolIcon(fallback, size: size)
        }
    }
}
