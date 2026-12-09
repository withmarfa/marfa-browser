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
                    Button("Check for Updates…") { updater.checkForUpdates() }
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
                Button("Quit \(Self.appName)") { root.quit() }
                    .keyboardShortcut("q")
            }
        }
        WindowGroup(for: ItemWindowValue.self) { $value in
            Group {
                if let value, let shell = root.shell {
                    ItemWindowView(
                        value: value, services: shell.services, backend: shell.backend, setAside: shell.setAside,
                        bringBrowserForward: { [windows = root.browserWindows] in ShownWindow.bringForward(windows) }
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

/// Owns what the app is made of, so every quit is decided with the app's text fields from launch, whichever window
/// draws first, and takes the quit from AppKit.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// What the app is made of, made before any scene draws.
    let root = AppRoot()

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
    @objc private func quitEvent(_ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor) {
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

    /// Answers every quit Apple Event still waiting that the app quits.
    func applicationWillTerminate(_ notification: Notification) {
        root.quitDecision.ended()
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
    /// Tells the person which text could not be kept, and asks whether to quit anyway.
    ///
    /// Quitting is the person's choice, never the app's.
    static func askQuitAnyway(_ report: FlushReport) async -> Bool {
        let alert = NSAlert()
        alert.messageText = "Some text could not be saved"
        alert.informativeText = AppRoot.words(for: report)
        alert.addButton(withTitle: "Don’t Quit")
        alert.addButton(withTitle: "Quit Anyway")
        return await ask(alert) == .alertSecondButtonReturn
    }

    /// Asks whether to stop the work under way on this Mac's programs and quit.
    static func askToStopWork(_ question: InstallQuitQuestion) async -> Bool {
        let alert = NSAlert()
        alert.messageText = question.title
        alert.informativeText = question.message
        alert.addButton(withTitle: question.dontQuit)
        alert.addButton(withTitle: question.quit).hasDestructiveAction = true
        return await ask(alert) == .alertSecondButtonReturn
    }

    /// Shows `alert` in front, and waits for the person's answer while the app's other main-actor work goes on.
    ///
    /// `runModal()` called inside a main-actor job holds the main queue, so no other job runs until the alert goes:
    /// windows behind it stop following what they show, such as an install that ends. Run from a timer instead, the
    /// alert's modal loop serves the main queue.
    private static func ask(_ alert: NSAlert) async -> NSApplication.ModalResponse {
        await withCheckedContinuation { answered in
            let show = Timer(timeInterval: 0, repeats: false) { _ in
                MainActor.assumeIsolated {
                    NSApplication.shared.activate()
                    answered.resume(returning: alert.runModal())
                }
            }
            RunLoop.main.add(show, forMode: .common)
        }
    }
}
