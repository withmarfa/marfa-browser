import AppKit
import AppSettings
import BrowserCore
import BrowserShell
import ItemEditor
import ItemLinks
import MarfaConnection
import Setup
import SwiftUI
import Updates

@main
struct AppMain: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var root = AppRoot()

    var body: some Scene {
        WindowGroup(id: BrowserWindows.sceneID) {
            ContentView(root: root)
                .appearance(of: root.preferences)
                .onAppear {
                    delegate.unsavedText = root.unsavedText
                    delegate.signOuts = root.signOuts
                }
                .onOpenURL { root.open(url: $0) }
                .linkAlerts(of: root)
                .takesLinks(of: root)
        }
        .defaultWindowPlacement { _, context in
            WindowPlacement(.center, size: BrowserShell.defaultWindowSize(in: context.defaultDisplay.visibleRect.size))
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
            ShellCommands(
                catalog: root.commands, bindings: ShortcutBindings(overrides: root.shortcuts.overrides),
                closeMarfa: .init(isEnabled: root.connection != nil) { Task { await root.disconnect() } })
            CommandGroup(replacing: .appTermination) {
                Button("Quit \(Self.appName)") { root.quit(delegate) }
                    .keyboardShortcut("q")
            }
        }
        WindowGroup(for: ItemWindowValue.self) { $value in
            Group {
                if let value, let shell = root.shell {
                    ItemWindowView(
                        value: value, services: shell.services, backend: shell.backend, setAside: shell.setAside
                    )
                    .appearance(of: root.preferences)
                } else {
                    ContentUnavailableView("No Marfa is open", systemImage: "externaldrive.badge.xmark")
                }
            }
            .unkeptTextReports(root.editorReports)
        }
        Window(SetupView.windowTitle, id: SetupView.windowID) {
            SetupView(flow: root.setup)
                .appearance(of: root.preferences)
                .onAppear { root.isSetupShown = true }
                .onDisappear { root.isSetupShown = false }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
        .defaultWindowPlacement { _, _ in WindowPlacement(.center) }
        Settings {
            AppSettingsView(
                preferences: root.preferences, shortcuts: root.shortcuts, icon: root.appIcon, links: root.openLinks,
                updates: root.updater, account: root.account, recentlyOpened: root.recentlyOpened
            )
            .appearance(of: root.preferences)
            .modifier(SignOutDialog(prompt: root.signOutPrompt, readsWindowClose: true))
        }
    }
}

extension AppMain {
    /// The name the menu bar shows for the app.
    static var appName: String {
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        return name ?? ProcessInfo.processInfo.processName
    }
}

/// Holds the app back from quitting until every text field has saved.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The app's text fields, set when the first window appears.
    var unsavedText: UnsavedText?
    /// The app's sign-outs, which a quit stops before the text fields save, set when the first window appears.
    var signOuts: SignOutRunner?

    /// Set while the Quit command quits, once it has flushed and the person chose to quit, so AppKit's ask quits at once.
    var quitDecided = false

    /// Asks whether to quit, for a quit from the Dock or a logout.
    ///
    /// The Quit command decides first (``decideQuit()``), so it quits at once.
    func applicationShouldTerminate(_ application: NSApplication) -> NSApplication.TerminateReply {
        guard !quitDecided, let unsavedText, let signOuts, unsavedText.count > 0 || signOuts.isRunning else {
            return .terminateNow
        }
        Task { @MainActor in
            application.reply(toApplicationShouldTerminate: await decideQuit())
        }
        return .terminateLater
    }

    /// Stops the sign-outs and flushes the text fields, and when one cannot keep its text, asks whether to quit anyway.
    ///
    /// Don't Quit ends the quit. Quit Anyway acknowledges what the alert listed, so no window asks again.
    func decideQuit() async -> Bool {
        guard let unsavedText, let signOuts else { return true }
        let report = await signOuts.flush(unsavedText)
        let quits = report.canProceed || Self.confirmQuit(report)
        if !quits {
            unsavedText.quitStopped()
        } else if !report.canProceed {
            unsavedText.wentAhead()
        }
        return quits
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
