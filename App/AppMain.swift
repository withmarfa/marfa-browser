import AppKit
import AppSettings
import BrowserCore
import BrowserDesign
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
    private var root: AppRoot { delegate.root }

    var body: some Scene {
        WindowGroup(id: BrowserWindows.sceneID) {
            ContentView(root: root)
                .appearance(of: root.preferences)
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
                    Button(BrowserCore.Words.menuCheckForUpdates.string) { updater.checkForUpdates() }
                        .disabled(!updater.canCheckForUpdates)
                }
            }
            ShellCommands(
                catalog: root.commands, bindings: ShortcutBindings(overrides: root.shortcuts.overrides),
                closeMarfa: .init(isEnabled: root.connection != nil) { Task { await root.disconnect() } },
                menuIcons: root.preferences.menuStyle.menuIcons,
                noWindow: .init(
                    windowTitle: Self.appName, isMarfaOpen: root.connection != nil, navigation: root.navigation,
                    showBrowser: { [windows = root.browserWindows] in ShownWindow.bringForward(windows) }))
            CommandGroup(replacing: .appTermination) {
                Button(BrowserCore.Words.menuQuit(Self.appName)) { root.quit() }
                    .keyboardShortcut("q")
            }
        }
        WindowGroup(for: ItemWindowValue.self) { $value in
            Group {
                if let value, let shell = root.shell {
                    ItemWindowView(
                        value: value, marfa: shell.marfa,
                        bringBrowserForward: { [windows = root.browserWindows] in ShownWindow.bringForward(windows) }
                    )
                    .id(ObjectIdentifier(shell.marfa))
                    .appearance(of: root.preferences)
                } else {
                    ContentUnavailableView(
                        BrowserCore.Words.windowNoMarfaOpen.string, systemImage: "externaldrive.badge.xmark")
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

/// Owns what the app is made of, so every quit is decided with the app's text fields from launch, whichever window
/// draws first, and takes the quit from AppKit.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// What the app is made of, made before any scene draws.
    let root = AppRoot(defaults: .standard)

    /// Takes the quit Apple Event from AppKit, which the Dock, a logout, a restart and a script send, and Sparkle's
    /// installer too for Install and Relaunch (`NSRunningApplication.terminate()` from its own process).
    ///
    /// AppKit's own handler calls `terminate(_:)` at once, where SwiftUI asks a window's dismissal dialog before the
    /// delegate: a quit then met the setup window's question about closing it, and was dropped when that question went.
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(quitEvent(_:withReplyEvent:)), forEventClass: AEEventClass(kCoreEventClass),
            andEventID: AEEventID(kAEQuitApplication))
    }

    /// Quits as the Quit command does, and answers the event once it is known whether the app quits: Don't Quit, or a
    /// quit something stopped, answers that the person cancelled, which also stops a logout.
    @objc private func quitEvent(_: NSAppleEventDescriptor, withReplyEvent _: NSAppleEventDescriptor) {
        let events = NSAppleEventManager.shared()
        guard let suspension = events.suspendCurrentAppleEvent() else {
            root.quit()
            return
        }
        root.quit { quits in
            if !quits {
                events.replyAppleEvent(forSuspensionID: suspension).setParam(
                    NSAppleEventDescriptor(int32: Int32(userCanceledErr)), forKeyword: AEKeyword(keyErrorNumber))
            }
            events.resume(withSuspensionID: suspension)
        }
    }

    /// Answers every quit Apple Event still waiting that the app quits, and stops the bridge a Debug build ran.
    func applicationWillTerminate(_ notification: Notification) {
        root.quitDecision.ended()
        root.bridge.appEnded()
    }

    /// Reads the bridge again, as the person may have changed its permissions in System Settings while away.
    func applicationDidBecomeActive(_ notification: Notification) {
        let bridge = root.bridge
        Task { await bridge.read() }
    }

    /// Asks whether to quit, for a `terminate(_:)` the app did not start itself.
    ///
    /// The Quit command and a quit Apple Event, an update's relaunch among them, decide first
    /// (`AppRoot.quit(answer:)`), so they quit at once.
    func applicationShouldTerminate(_ application: NSApplication) -> NSApplication.TerminateReply {
        let decision = root.quitDecision
        switch decision.unstartedQuit() {
        case .now: return .terminateNow
        case .cancel: return .terminateCancel
        case .later:
            Task { @MainActor in
                application.reply(toApplicationShouldTerminate: await decision.decide())
            }
            return .terminateLater
        }
    }
}

/// The two questions a quit asks the person.
@MainActor
enum QuitAlerts {
    /// Tells the person which text could not be kept and which work did not finish, and asks whether to quit anyway.
    ///
    /// Quitting is the person's choice, never the app's.
    static func askQuitAnyway(_ report: FlushReport) async -> Bool {
        let alert = NSAlert()
        alert.messageText = report.quitAlertTitle
        alert.informativeText = AppRoot.words(for: report)
        alert.addButton(withTitle: BrowserCore.Words.quitDontQuit.string)
        alert.addButton(withTitle: BrowserCore.Words.quitQuitAnyway.string)
        return await StandaloneAlert.show(alert) == .alertSecondButtonReturn
    }

    /// Asks whether to stop the work under way on this Mac's programs and quit.
    static func askToStopWork(_ question: InstallQuitQuestion) async -> Bool {
        let alert = NSAlert()
        alert.messageText = question.title
        alert.informativeText = question.message
        alert.addButton(withTitle: question.dontQuit)
        alert.addButton(withTitle: question.quit).hasDestructiveAction = true
        return await StandaloneAlert.show(alert) == .alertSecondButtonReturn
    }
}
