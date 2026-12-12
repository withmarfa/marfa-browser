import AppKit

/// One pinned Iconify icon set Marfa accepts icon IDs from, drawn as template images.
///
/// Each set's drawings are in its own resource file, written by its script in `Scripts/`. A set draws every icon on a
/// 24 grid, either stroked (Lucide) or filled (Simple Icons).
struct IconSet: Sendable {
    /// How a set draws its icons.
    enum Style: Sendable {
        /// Outlined with a stroke of this width. Lucide's own stroke is 2, which the design thins for a type's icon.
        case stroked(width: String)
        /// Filled shapes with no stroke.
        case filled
    }

    /// The prefix of an icon ID in this set, such as `lucide` in `lucide:calendar-days`.
    let prefix: String
    /// The release of the npm package the drawings are from.
    let version: String
    /// The drawings, keyed by icon name.
    let icons: [String: String]
    /// Other names for an icon, keyed by the other name, with the icon's own name as the value.
    let aliases: [String: String]

    private let style: Style
    private let images = ImageCache()

    /// The side of the grid every icon is drawn on.
    static let grid: CGFloat = 24

    /// Loads a set from its resource file, `<resource>.json` in the package's bundle.
    init(prefix: String, resource: String, style: Style) {
        self.prefix = prefix
        self.style = style
        let release = DesignResources.bundle.url(forResource: resource, withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(Release.self, from: $0) }
        version = release?.version ?? ""
        icons = release?.icons ?? [:]
        aliases = release?.aliases ?? [:]
    }

    /// The icon's name in this set, from an ID such as `lucide:sticky-note`.
    ///
    /// The result is `nil` for an ID from another set and for a name the pinned release does not hold. Another name
    /// for an icon gives the icon's own name.
    func name(for icon: String) -> String? {
        guard let colon = icon.firstIndex(of: ":"), icon[..<colon] == prefix else { return nil }
        let name = String(icon[icon.index(after: colon)...])
        if icons[name] != nil { return name }
        return aliases[name]
    }

    /// The icon as a template image on the grid, or `nil` when the set does not hold it.
    func image(for icon: String) -> NSImage? {
        guard let name = name(for: icon), let body = icons[name] else { return nil }
        if let image = images.object(forKey: name) { return image }
        guard let image = NSImage(data: Data(document(body).utf8)) else { return nil }
        image.size = NSSize(width: IconSet.grid, height: IconSet.grid)
        image.isTemplate = true
        images.setObject(image, forKey: name)
        return image
    }

    /// The icon at a menu's icon size, in `tint`, or as a template the menu draws in its own color for `nil`.
    ///
    /// A menu takes an image as it is made, so the tint is drawn into it.
    @MainActor func menuImage(for icon: String, tint: NSColor?) -> NSImage? {
        guard let drawing = image(for: icon) else { return nil }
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

    /// The drawing as a standalone SVG document in black, which the template image takes its color from.
    func document(_ body: String) -> String {
        var drawn = body.replacing("currentColor", with: "#000")
        if case .stroked(let width) = style {
            drawn = drawn.replacing("stroke-width=\"2\"", with: "stroke-width=\"\(width)\"")
        }
        let open =
            "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"24\" height=\"24\" viewBox=\"0 0 24 24\">"
        return open + drawn + "</svg>"
    }

    private struct Release: Decodable {
        let version: String
        let icons: [String: String]
        let aliases: [String: String]
    }

    /// Images already made from the set's drawings, which never change, so that a list does not make them again.
    private final class ImageCache: @unchecked Sendable {
        private let cache = NSCache<NSString, NSImage>()

        func object(forKey key: String) -> NSImage? { cache.object(forKey: key as NSString) }
        func setObject(_ image: NSImage, forKey key: String) { cache.setObject(image, forKey: key as NSString) }
    }
}
