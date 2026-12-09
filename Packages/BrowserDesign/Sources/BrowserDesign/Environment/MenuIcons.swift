import SwiftUI

/// Whether the app's own menus show each command's symbol beside its name, which Settings sets.
public enum MenuIcons: String, CaseIterable, Sendable {
    /// Each command's symbol shows beside its name.
    case shown
    /// The Mac's own way: on macOS 27 a menu item made from a `Label` shows only its name.
    case system
}

extension EnvironmentValues {
    /// Whether the app's own menus show each command's symbol, which Settings sets.
    @Entry public var menuIcons: MenuIcons = .shown
}

/// Draws the items of a menu with their symbols, or as the Mac does, as `icons` says.
///
/// A `Label` in a Mac menu shows its name alone unless the menu asks for the title and the icon. The Mac's way sets the
/// automatic style again, so a style set around the menu, such as on its button, does not reach its items.
private struct MenuItemIcons: ViewModifier {
    let icons: MenuIcons

    func body(content: Content) -> some View {
        switch icons {
        case .shown: content.labelStyle(.titleAndIcon)
        case .system: content.labelStyle(.automatic)
        }
    }
}

private struct MenuItemIconsFromEnvironment: ViewModifier {
    @Environment(\.menuIcons) private var menuIcons

    func body(content: Content) -> some View {
        content.menuItemIcons(menuIcons)
    }
}

extension View {
    /// Draws the items of the menu this view holds as the `menuIcons` environment value says.
    ///
    /// Apply it to a menu's content, such as inside `Menu { }` or `.contextMenu { }`, never to a window: the choice
    /// redraws what it is applied to.
    public func menuItemIcons() -> some View {
        modifier(MenuItemIconsFromEnvironment())
    }

    /// Draws the items of the menu this view holds as `icons` says, for a menu that cannot read the environment, such
    /// as the menu bar's, whose `Commands` have no window.
    public func menuItemIcons(_ icons: MenuIcons) -> some View {
        modifier(MenuItemIcons(icons: icons))
    }
}
