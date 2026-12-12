/// The Simple Icons set of brand marks, which Marfa takes a plugin's or a source's mark from.
///
/// Each mark is a trademark of its owner. `Scripts/simple-icons.py` writes the pinned release's drawings to the
/// package's resources, and the set's CC0 1.0 notice is beside them.
enum SimpleIcons {
    /// The pinned release, drawn filled.
    static let set = IconSet(prefix: "simple-icons", resource: "simple-icons", style: .filled)
}
