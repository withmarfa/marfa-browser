import SwiftUI

/// The color a type's icon is drawn in, worked out from the type's family and never chosen for one item.
public enum TypeFamily: String, CaseIterable, Sendable {
    /// Notes, highlights and books.
    case gold
    /// Bookmarks, events and places.
    case clay
    /// Tasks and tables.
    case leaf
    /// People, conversations and messages.
    case teal
    /// Images, collections and web pages.
    case sky
    /// Sound, video and media.
    case violet
    /// A plugin's own types.
    case pink
    /// Files, entities, articles and a person's own types.
    case slate

    /// The family's color.
    public var color: Color {
        switch self {
        case .gold: ColorAsset.typeGold.color
        case .clay: ColorAsset.typeClay.color
        case .leaf: ColorAsset.typeLeaf.color
        case .teal: ColorAsset.typeTeal.color
        case .sky: ColorAsset.typeSky.color
        case .violet: ColorAsset.typeViolet.color
        case .pink: ColorAsset.typePink.color
        case .slate: ColorAsset.typeSlate.color
        }
    }

    /// The family's color for an image a menu draws, which a menu takes as it is made and not from a foreground style.
    var nsColor: NSColor {
        let asset: ColorAsset =
            switch self {
            case .gold: .typeGold
            case .clay: .typeClay
            case .leaf: .typeLeaf
            case .teal: .typeTeal
            case .sky: .typeSky
            case .violet: .typeViolet
            case .pink: .typePink
            case .slate: .typeSlate
            }
        return NSColor(named: asset.rawValue, bundle: DesignResources.bundle) ?? .secondaryLabelColor
    }

    /// The family's color as a quiet fill, for the preview of an item with no picture.
    public var fill: Color { color.opacity(Self.fillOpacity) }

    private static let fillOpacity = 0.16

    /// The family of a type.
    ///
    /// A type Marfa ships has its own family. Any other type takes the family of its nearest ancestor that Marfa
    /// ships, so a plugin's kind of task is the color of a task. A type with no such ancestor is pink when a plugin
    /// registered it, and slate otherwise.
    ///
    /// - Parameters:
    ///   - id: The type's ID, such as `core.file.image`.
    ///   - ancestors: The type's parent, then that type's parent, and so on. Leave it empty for a type Marfa ships,
    ///     whose parent is its ID without the last part.
    ///   - isFromPlugin: Whether a plugin registered the type.
    public static func of(type id: String, ancestors: [String] = [], isFromPlugin: Bool = false) -> TypeFamily {
        for candidate in [id] + ancestors + shippedParents(of: id) {
            if let family = shipped[candidate] { return family }
        }
        return isFromPlugin ? .pink : .slate
    }

    private static func shippedParents(of id: String) -> [String] {
        guard id.hasPrefix("core.") else { return [] }
        var parts = id.split(separator: ".")
        var parents: [String] = []
        while parts.count > 2 {
            parts.removeLast()
            parents.append(parts.joined(separator: "."))
        }
        return parents
    }

    private static let shipped: [String: TypeFamily] = [
        "core.note": .gold, "core.highlight": .gold, "core.media.book": .gold,
        "core.bookmark": .clay, "core.event": .clay, "core.entity.place": .clay,
        "core.task": .leaf, "core.table": .leaf,
        "core.entity.person": .teal, "core.conversation": .teal, "core.message": .teal,
        "core.file.image": .sky, "core.collection": .sky, "core.file.webpage": .sky,
        "core.file.audio": .violet, "core.file.video": .violet, "core.media": .violet,
        "core.file": .slate, "core.entity": .slate, "core.media.article": .slate,
    ]
}

/// Whether a type's icon is drawn in its family's color.
public enum TypeIconStyle: String, CaseIterable, Sendable, Codable {
    /// Each icon is drawn in its family's color.
    case color
    /// Every icon is drawn in the quiet gray.
    case gray
}

extension EnvironmentValues {
    /// Whether a type's icon is drawn in its family's color, which Settings sets.
    @Entry public var typeIconStyle: TypeIconStyle = .color
}

/// A type's icon: the Lucide icon the type names, in the color of the type's family.
///
/// A type with no icon, with an icon from another set or with a name the pinned Lucide release does not hold is
/// drawn with the file icon.
public struct TypeIcon: View {
    @Environment(\.typeIconStyle) private var style
    private let icon: String?
    private let family: TypeFamily
    private let size: CGFloat

    /// Creates a type's icon.
    ///
    /// - Parameters:
    ///   - icon: The type's icon ID as Marfa gives it, such as `lucide:sticky-note`.
    ///   - family: The type's family, from ``TypeFamily/of(type:ancestors:isFromPlugin:)``.
    ///   - size: The side of the icon: 16 in rows, menus and the panel, 14 in the sidebar.
    public init(_ icon: String?, family: TypeFamily, size: CGFloat = PartSize.icon) {
        self.icon = icon
        self.family = family
        self.size = size
    }

    public var body: some View {
        LucideIcon(icon ?? TypeIcon.fallback, size: size)
            .foregroundStyle(style == .color ? family.color : DesignColor.textSecondary)
    }

    static let fallback = "lucide:file"
}

/// A Lucide icon as a template image that takes the foreground style.
public struct LucideIcon: View {
    private let icon: String
    private let size: CGFloat

    /// Creates an icon from an icon ID or a bare Lucide name.
    public init(_ icon: String, size: CGFloat = PartSize.icon) {
        self.icon = icon
        self.size = size
    }

    public var body: some View {
        if let image = Lucide.image(for: icon) ?? Lucide.image(for: TypeIcon.fallback) {
            Image(nsImage: image)
                .renderingMode(.template)
                .resizable()
                .scaledFrame(width: size, height: size)
                .accessibilityHidden(true)
        }
    }
}

/// A type's icon for the inside of a menu, which draws an image and nothing built on one.
///
/// It is the icon ``TypeIcon`` draws, 16 square, in the family's color or the quiet gray as Settings chooses. Hand the
/// result straight to a `Label`'s icon: a menu drops an icon that is a view wrapping the image.
public enum MenuTypeIcon {
    /// The icon as an image.
    ///
    /// - Parameters:
    ///   - icon: The type's Iconify identifier, or `nil` for the fallback.
    ///   - family: The type's family, which sets its color.
    ///   - style: The Settings choice of color or gray.
    @MainActor public static func image(_ icon: String?, family: TypeFamily, style: TypeIconStyle) -> Image {
        Image(nsImage: Lucide.menuImage(icon ?? TypeIcon.fallback, tint: style == .color ? family.nsColor : nil))
    }
}
