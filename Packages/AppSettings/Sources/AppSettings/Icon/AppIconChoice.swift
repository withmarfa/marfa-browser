import AppKit

/// The icons a person can give the app in the Dock: the six colours of the Marfa icon.
public enum AppIconChoice: String, CaseIterable, Identifiable, Sendable {
    case sky, cobalt, sea, leaf, marigold, adobe

    /// The icon the app's bundle carries, which the Dock shows unless the person chooses another.
    public static let standard = AppIconChoice.sky

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sky: Words.iconSky
        case .cobalt: Words.iconCobalt
        case .sea: Words.iconSea
        case .leaf: Words.iconLeaf
        case .marigold: Words.iconMarigold
        case .adobe: Words.iconAdobe
        }
    }

    /// The square picture of the icon, as the design files have it.
    var artwork: NSImage? {
        guard let url = Bundle.module.url(forResource: "marfa-app-icon-\(rawValue)-1024", withExtension: "png") else {
            return nil
        }
        return NSImage(contentsOf: url)
    }

    /// The icon as the Dock draws it: the tile at 824 points on a 1024 canvas, corners rounded, clear around it.
    ///
    /// The Mac rounds the icon of a bundle itself but takes an image given while the app runs as it is.
    var dockImage: NSImage? {
        guard let artwork else { return nil }
        return Self.tile(of: artwork)
    }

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
