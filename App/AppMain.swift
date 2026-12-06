import AppKit
import AppSettings
import BrowserCore
import MarfaConnection
import SwiftUI
import Updates

@main
struct AppMain: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var root = AppRoot()

    var body: some Scene {
        WindowGroup {
            ContentView(root: root)
                .preferredColorScheme(root.preferences.theme.colorScheme)
                .onAppear { delegate.unsavedText = root.unsavedText }
                .onOpenURL { root.open(url: $0) }
        }
        .commands {
            // A build with no feed and no key has no updater, so the menu item does not exist.
            if let updater = root.updater {
                CommandGroup(after: .appInfo) {
                    Button("Check for Updates…") { updater.checkForUpdates() }
                        .disabled(!updater.canCheckForUpdates)
                }
            }
            NavigationCommands(navigation: root.navigation)
        }
        Settings {
            AppSettingsView(preferences: root.preferences)
        }
    }
}

/// The commands that move through the places the browser has been.
///
/// Each package adds the menu items for its own commands here or in its own view's toolbar, reading its entries from
/// the command catalog, so no package edits another's menu.
private struct NavigationCommands: Commands {
    let navigation: NavigationHub

    var body: some Commands {
        CommandGroup(after: .toolbar) {
            Button(BrowserCommand.back.title) { navigation.back() }
                .keyboardShortcut(BrowserCommand.back)
                .disabled(!navigation.canGoBack)
            Button(BrowserCommand.forward.title) { navigation.forward() }
                .keyboardShortcut(BrowserCommand.forward)
                .disabled(!navigation.canGoForward)
        }
    }
}

extension AppTheme {
    /// The color scheme this theme forces, or `nil` to follow the system.
    fileprivate var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

extension View {
    /// Gives the view the shortcut a command carries, when it has one.
    @ViewBuilder fileprivate func keyboardShortcut(_ command: BrowserCommand) -> some View {
        if let shortcut = command.defaultShortcut {
            keyboardShortcut(KeyEquivalent(shortcut.key), modifiers: shortcut.modifiers.eventModifiers)
        } else {
            self
        }
    }
}

extension CommandModifiers {
    fileprivate var eventModifiers: EventModifiers {
        var result: EventModifiers = []
        if contains(.command) { result.insert(.command) }
        if contains(.shift) { result.insert(.shift) }
        if contains(.option) { result.insert(.option) }
        if contains(.control) { result.insert(.control) }
        return result
    }
}

/// Holds the app back from quitting until every text field has saved.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The app's text fields, set when the first window appears.
    var unsavedText: UnsavedText?

    func applicationShouldTerminate(_ application: NSApplication) -> NSApplication.TerminateReply {
        guard let unsavedText, unsavedText.count > 0 else { return .terminateNow }
        Task { @MainActor in
            let report = await unsavedText.flushAll()
            application.reply(toApplicationShouldTerminate: report.canProceed || Self.confirmQuit(report))
        }
        return .terminateLater
    }

    /// Tells the person which text could not be kept, and asks whether to quit anyway.
    ///
    /// Quitting is the person's choice, never the app's.
    @MainActor
    private static func confirmQuit(_ report: FlushReport) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Some text could not be saved"
        alert.informativeText = AppRoot.words(for: report)
        alert.addButton(withTitle: "Don’t Quit")
        alert.addButton(withTitle: "Quit Anyway")
        return alert.runModal() == .alertSecondButtonReturn
    }
}
