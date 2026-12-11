import AppKit

/// The icons a person can give the app in the Dock: the six colours of the Marfa icon.
public enum AppIconChoice: String, CaseIterable, Identifiable, Sendable {
    case sky, cobalt, sea, leaf, marigold, adobe

    /// The icon the app's bundle carries, which the Dock shows unless the person chooses another.
    public static let standard = AppIconChoice.sky

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sky: Words.iconSky.string
        case .cobalt: Words.iconCobalt.string
        case .sea: Words.iconSea.string
        case .leaf: Words.iconLeaf.string
        case .marigold: Words.iconMarigold.string
        case .adobe: Words.iconAdobe.string
        }
    }

    /// The square picture of the icon for the light appearance, as the design files have it.
    var artwork: NSImage? { artwork(for: .light) }

    /// The square picture of the icon for `appearance`.
    ///
    /// The design files hold no dark picture of the choosable colours yet, so the dark appearance draws the light one.
    /// A file named `marfa-app-icon-<name>-dark-1024.png` in the package's resources takes over by itself.
    func artwork(for appearance: IconAppearance) -> NSImage? {
        for name in artworkNames(for: appearance) {
            if let url = Bundle.module.url(forResource: name, withExtension: "png") {
                return NSImage(contentsOf: url)
            }
        }
        return nil
    }

    /// The file names to try for `appearance`, best first.
    func artworkNames(for appearance: IconAppearance) -> [String] {
        let light = "marfa-app-icon-\(rawValue)-1024"
        switch appearance {
        case .light: return [light]
        case .dark: return ["marfa-app-icon-\(rawValue)-dark-1024", light]
        }
    }

    /// The icon as the Dock draws it for `appearance`: the tile at 824 points on a 1024 canvas, corners rounded, clear
    /// around it.
    ///
    /// The Mac rounds the icon of a bundle itself but takes an image given while the app runs as it is. The image draws
    /// itself at the size the Dock asks for, so it is never scaled up from a smaller picture.
    func dockImage(for appearance: IconAppearance) -> NSImage? {
        guard let artwork = artwork(for: appearance) else { return nil }
        return Self.tile(of: artwork)
    }

    var dockImage: NSImage? { dockImage(for: .light) }

    static func tile(of artwork: NSImage) -> NSImage {
        let canvas = NSSize(width: 1024, height: 1024)
        return NSImage(size: canvas, flipped: false) { _ in
            let frame = NSRect(x: 100, y: 100, width: 824, height: 824)
            NSBezierPath(roundedRect: frame, xRadius: 185.4, yRadius: 185.4).addClip()
            artwork.draw(in: frame)
            return true
        }
    }
}

/// Whether the Dock draws the app in its light or its dark appearance.
enum IconAppearance: Sendable {
    case light, dark

    init(_ appearance: NSAppearance) {
        self = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light
    }
}
