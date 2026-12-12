/// The Lucide icon set, the one a bare icon name belongs to.
///
/// Marfa checks a type's icon against one pinned release of Lucide. `Scripts/lucide-icons.py` writes that release's
/// drawings to the package's resources, and Lucide's license is beside them.
enum Lucide {
    /// The pinned release, drawn stroked.
    static let set = IconSet(prefix: "lucide", resource: "lucide", style: .stroked(width: "1.75"))
}
