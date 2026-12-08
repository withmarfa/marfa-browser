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
                .onAppear { delegate.take(root) }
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
                .onAppear {
                    delegate.take(root)
                    root.isSetupShown = true
                }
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

/// Holds the app back from quitting until every text field has saved, and until the work on this Mac's programs it
/// stops has ended.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The app's text fields, set when the first window appears.
    var unsavedText: UnsavedText?
    /// The app's sign-outs, which a quit stops before the text fields save, set when the first window appears.
    var signOuts: SignOutRunner?
    /// The programs the app installs, whose work a quit asks about and stops, set when the first window appears.
    var programs: LocalPrograms?
    // Decides a quit Apple Event as the Quit command does.
    private var root: AppRoot?

    /// Set while the Quit command quits, once it has flushed and the person chose to quit, so AppKit's ask quits at once.
    var quitDecided = false
    // A quit the app did not decide (an update's relaunch) while one is deciding would ask again and could stop it.
    private var isDeciding = false

    /// Takes what a quit decides on from the app, when a browser window or the setup window appears.
    func take(_ root: AppRoot) {
        unsavedText = root.unsavedText
        signOuts = root.signOuts
        programs = root.programs
        self.root = root
    }

    /// Takes the quit Apple Event from AppKit, which the Dock, a logout, a restart and a script send.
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
        guard let root else {
            NSApp.terminate(nil)
            return
        }
        let events = NSAppleEventManager.shared()
        guard let suspension = events.suspendCurrentAppleEvent() else {
            root.quit(self)
            return
        }
        root.quit(self) { quits in
            if !quits {
                events.replyAppleEvent(forSuspensionID: suspension).setParam(
                    NSAppleEventDescriptor(int32: Int32(userCanceledErr)), forKeyword: AEKeyword(keyErrorNumber))
            }
            events.resume(withSuspensionID: suspension)
        }
    }

    /// Answers every quit Apple Event still waiting that the app quits.
    func applicationWillTerminate(_ notification: Notification) {
        unsavedText?.quitEnded()
    }

    /// Asks whether to quit, for a quit the app did not decide itself, such as an update's relaunch.
    ///
    /// The Quit command and a quit Apple Event decide first (``decideQuit()``), so they quit at once.
    func applicationShouldTerminate(_ application: NSApplication) -> NSApplication.TerminateReply {
        if isDeciding { return .terminateCancel }
        guard !quitDecided, let unsavedText, let signOuts,
            unsavedText.count > 0 || signOuts.isRunning || programs?.hasWorkToFinish == true
        else {
            return .terminateNow
        }
        guard unsavedText.quitStarted() else { return .terminateCancel }
        Task { @MainActor in
            application.reply(toApplicationShouldTerminate: await decideQuit())
        }
        return .terminateLater
    }

    /// Asks whether to stop the work under way on this Mac's programs, stops the sign-outs and flushes the text fields,
    /// and when one cannot keep its text, asks whether to quit anyway; once the quit goes ahead, stops that work and waits
    /// for it to end.
    ///
    /// Don't Quit ends the quit and leaves the work going. Quit Anyway acknowledges what the alert listed, so no
    /// window asks again.
    func decideQuit() async -> Bool {
        guard let unsavedText, let signOuts else { return true }
        isDeciding = true
        defer { isDeciding = false }
        let decideText: @MainActor @Sendable () async -> Bool = {
            let report = await signOuts.flush(unsavedText)
            if report.canProceed { return true }
            guard await Self.confirmQuit(report) else { return false }
            unsavedText.wentAhead()
            return true
        }
        let quits =
            if let programs {
                await programs.decideQuit(asking: Self.confirmStopInstalling, then: decideText)
            } else {
                await decideText()
            }
        if !quits { unsavedText.quitStopped() }
        return quits
    }

    /// Tells the person which text could not be kept, and asks whether to quit anyway.
    ///
    /// Quitting is the person's choice, never the app's.
    @MainActor
    private static func confirmQuit(_ report: FlushReport) async -> Bool {
        let alert = NSAlert()
        alert.messageText = "Some text could not be saved"
        alert.informativeText = AppRoot.words(for: report)
        alert.addButton(withTitle: "Don’t Quit")
        alert.addButton(withTitle: "Quit Anyway")
        return await ask(alert) == .alertSecondButtonReturn
    }

    /// Asks whether to stop the work under way on this Mac's programs and quit.
    @MainActor
    private static func confirmStopInstalling(_ question: InstallQuitQuestion) async -> Bool {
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
    @MainActor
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
