import AppKit

/// The Lucide icons Marfa accepts as a type's icon, as template images.
///
/// Marfa checks a type's icon against one pinned release of the Lucide set. `Scripts/lucide-icons.py` writes that
/// release's drawings to the package's resources, and Lucide's license is beside them.
public enum Lucide {
    /// The prefix of a Lucide icon in an icon ID, such as `lucide:calendar-days`.
    public static let prefix = "lucide"

    /// The release of `@iconify-json/lucide` the drawings are from.
    public static var version: String { iconSet.version }

    /// How many icons the set holds, not counting other names for the same icon.
    public static var count: Int { iconSet.icons.count }

    /// Lucide's license notice, for a list of acknowledgments.
    public static var license: String {
        guard let url = DesignResources.bundle.url(forResource: "Lucide-LICENSE", withExtension: "txt"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return "" }
        return text
    }

    /// The icon's name in the set, from an icon ID or a bare name.
    ///
    /// The result is `nil` for an ID from another set, such as `simple-icons:github`, and for a name the pinned
    /// release does not hold. Another name for an icon gives the icon's own name.
    public static func name(for icon: String) -> String? {
        var name = Substring(icon)
        if let colon = icon.firstIndex(of: ":") {
            guard icon[..<colon] == prefix else { return nil }
            name = icon[icon.index(after: colon)...]
        }
        let key = String(name)
        if iconSet.icons[key] != nil { return key }
        return iconSet.aliases[key]
    }

    /// The icon as a template image on a 24 by 24 grid, or `nil` when the set does not hold it.
    public static func image(for icon: String) -> NSImage? {
        guard let name = name(for: icon), let body = iconSet.icons[name] else { return nil }
        if let image = images.object(forKey: name as NSString) { return image }
        guard let image = NSImage(data: Data(document(body).utf8)) else { return nil }
        image.size = NSSize(width: grid, height: grid)
        image.isTemplate = true
        images.setObject(image, forKey: name as NSString)
        return image
    }

    /// The icon at the size of a menu's icon, in `tint`, or as a template the menu draws in its own color for `nil`.
    ///
    /// A menu takes an image as it is made, so the tint is drawn into it.
    @MainActor static func menuImage(_ icon: String, tint: NSColor?) -> NSImage {
        guard let drawing = image(for: icon) ?? image(for: TypeIcon.fallback) else { return NSImage() }
        let side = NSSize(width: PartSize.icon, height: PartSize.icon)
        guard let tint else {
            let template = NSImage(size: side, flipped: false) { rect in
                drawing.draw(in: rect)
                return true
            }
            template.isTemplate = true
            return template
        }
        return NSImage(size: side, flipped: false) { rect in
            drawing.draw(in: rect)
            tint.setFill()
            rect.fill(using: .sourceAtop)
            return true
        }
    }

    /// The side of the grid an icon is drawn on.
    static let grid: CGFloat = 24
    /// The stroke the design draws a type's icon with on the 24 grid, where Lucide's own is 2.
    static let strokeWidth = "1.75"

    static func document(_ body: String) -> String {
        let drawn =
            body
            .replacing("stroke-width=\"2\"", with: "stroke-width=\"\(strokeWidth)\"")
            .replacing("currentColor", with: "#000")
        let open = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"24\" height=\"24\" viewBox=\"0 0 24 24\">"
        return open + drawn + "</svg>"
    }

    struct IconSet: Decodable, Sendable {
        var version: String
        var icons: [String: String]
        var aliases: [String: String]

        static let empty = IconSet(version: "", icons: [:], aliases: [:])
    }

    static let iconSet: IconSet = {
        guard let url = DesignResources.bundle.url(forResource: "lucide", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let decoded = try? JSONDecoder().decode(IconSet.self, from: data)
        else { return .empty }
        return decoded
    }()

    /// Images already made from the set's drawings, which never change, so that a list does not make them again.
    private static let images = ImageCache()

    private final class ImageCache: @unchecked Sendable {
        private let cache = NSCache<NSString, NSImage>()

        func object(forKey key: NSString) -> NSImage? { cache.object(forKey: key) }
        func setObject(_ image: NSImage, forKey key: NSString) { cache.setObject(image, forKey: key) }
    }
}
