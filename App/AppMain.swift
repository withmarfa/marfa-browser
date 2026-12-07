import AppKit
import AppSettings
import BrowserCore
import BrowserShell
import ItemLinks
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
                .onAppear {
                    delegate.unsavedText = root.unsavedText
                    delegate.signOuts = root.signOuts
                }
                .onOpenURL { root.open(url: $0) }
                .linkAlerts(of: root)
                .takesLinks(of: root)
        }
        .handlesExternalEvents(matching: ["*"])
        .commands {
            // A build with no feed and no key has no updater, so the menu item does not exist.
            if let updater = root.updater {
                CommandGroup(after: .appInfo) {
                    Button("Check for Updates…") { updater.checkForUpdates() }
                        .disabled(!updater.canCheckForUpdates)
                }
            }
            // After Close: the shell replaces the new-item group, so a command placed after it would not show.
            CommandGroup(after: .saveItem) {
                Button("Close Marfa") { Task { await root.disconnect() } }
                    .disabled(root.connection == nil)
            }
            ShellCommands(catalog: root.commands, bindings: ShortcutBindings(overrides: root.shortcuts.overrides))
        }
        WindowGroup(for: ItemWindowValue.self) { $value in
            if let value, let shell = root.shell {
                ItemWindowView(
                    value: value, services: shell.services, backend: shell.backend, setAside: shell.setAside
                )
                .preferredColorScheme(root.preferences.theme.colorScheme)
            } else {
                ContentUnavailableView("No Marfa is open", systemImage: "externaldrive.badge.xmark")
            }
        }
        Settings {
            AppSettingsView(
                preferences: root.preferences, shortcuts: root.shortcuts, icon: root.appIcon, links: root.openLinks,
                updates: root.updater, files: root.fileCache
            )
            .preferredColorScheme(root.preferences.theme.colorScheme)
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

/// Holds the app back from quitting until every text field has saved.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The app's text fields, set when the first window appears.
    var unsavedText: UnsavedText?
    /// The app's sign-outs, which a quit stops before the text fields save, set when the first window appears.
    var signOuts: SignOutRunner?

    func applicationShouldTerminate(_ application: NSApplication) -> NSApplication.TerminateReply {
        guard let unsavedText, let signOuts, unsavedText.count > 0 || signOuts.isRunning else { return .terminateNow }
        Task { @MainActor in
            let report = await signOuts.flush(unsavedText)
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
