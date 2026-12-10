import AppKit
import BrowserCore
import BrowserDesign
import SwiftUI
import TestSupport
import Testing

@testable import AppSettings

@MainActor
struct MenuStyleTests {
    @MainActor private final class Seen {
        var icons: MenuIcons?
    }

    private struct Probe: View {
        let seen: Seen
        @Environment(\.menuIcons) private var icons

        var body: some View {
            seen.icons = icons
            return Color.clear
        }
    }

    /// What the windows' context menus read for the choice: the environment value the appearance sets.
    private func windowsMenuIcons(for choice: MenuStyleChoice) throws -> MenuIcons? {
        let defaults = try ScratchDefaults.make("menu-style")
        let preferences = AppPreferences(defaults: defaults)
        preferences.menuStyle = choice
        let seen = Seen()
        let host = NSHostingView(rootView: Probe(seen: seen).appearance(of: preferences))
        host.frame = NSRect(x: 0, y: 0, width: 50, height: 50)
        host.layoutSubtreeIfNeeded()
        return seen.icons
    }

    @Test(arguments: MenuStyleChoice.allCases) func theWindowsMenusReadWhatTheMenuBarIsGiven(choice: MenuStyleChoice)
        throws
    {
        #expect(try windowsMenuIcons(for: choice) == choice.menuIcons)
        #expect(choice.menuIcons == (choice == .withIcons ? .shown : .system))
    }
}
