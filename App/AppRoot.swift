import AppKit
import AppSettings
import AuthenticationServices
import BrowserCore
import BrowserShell
import Foundation
import ItemEditor
import ItemLinks
import Marfa
import MarfaConnection
import Observation
import OwnerPages
import Setup
import SwiftUI
import SystemConfiguration
import Updates
import os

/// What the app is made of: the connection to a Marfa, the services every package shares, and the updater.
///
/// This is the one place that composes the app. It makes the connection, builds `BrowserServices` from it and hands
/// each package what it needs through `BrowserCore`'s types. No package depends on the app, and none reaches another
/// package's types except through what this gives it.
@MainActor @Observable
final class AppRoot {
    /// The connection to the Marfa the app shows, once there is one.
    private(set) var connection: Connection?
    /// The updater, or nil where the build carries no feed or key.
    ///
    /// A Debug build has none.
    let updater: AppUpdater?
    /// Why the app could not make its connection, for the person to read.
    private(set) var problem: String?
    /// Why the app did not close the Marfa: a text field that could not keep its text. `nil` when it did.
    private(set) var unsavedProblem: String?
    /// The question about unsent changes a sign-out waits on, and why a sign-out did not happen, which the window active
    /// last shows, or an alert of its own when no window is open.
    let signOutPrompt = SignOutPrompt(standalone: SignOutAlerts.standalone)
    /// Runs the sign-out, and stops one that is asking before a quit or a disconnect saves the text fields.
    @ObservationIgnored private(set) lazy var signOuts = SignOutRunner(prompt: signOutPrompt)
    /// The reports of text an editor could not save as its window closed.
    ///
    /// The window active last shows each at once, or an alert of its own when no window is open. A report not yet read
    /// makes a quit or a sign-out ask.
    let editorReports: UnkeptTextReports

    /// Every text field that writes Marfa data registers here, and the app flushes them before it quits or signs out.
    let unsavedText: UnsavedText
    let navigation = NavigationHub()
    /// The browser windows that are open, and how to open one.
    let browserWindows = BrowserWindows()
    let preferences: AppPreferences
    /// Every command of the app: the foundation's and each package's.
    let commands = CommandCatalog(
        BrowserCommand.foundation, BrowserShell.commands, ItemEditor.commands, ItemLinkRouter.commands,
        AppSettings.commands, OwnerPages.commands)

    /// The settings window's models.
    let shortcuts: ShortcutStore
    let appIcon: AppIconStore
    let openLinks = OpenLinksModel()
    /// The open Marfa's recently opened items, which the Search pane counts and clears.
    @ObservationIgnored private(set) lazy var recentlyOpened = RecentlyOpenedModel(
        instanceID: { [weak self] in self?.connection?.opened?.instance.id }, defaults: defaults)
    /// The Account pane's model, which reads the open Marfa through the package and exports it on its schedule.
    @ObservationIgnored private(set) lazy var account = AccountPaneModel(
        control: MarfaAccount(
            connection: { [weak self] in self?.connection }, sync: { [weak self] in self?.shell?.sync },
            signOut: { [weak self] in await self?.signOut() }, unsavedText: unsavedText),
        instanceID: { [weak self] in self?.connection?.opened?.instance.id }, defaults: defaults)
    /// The programs the app installs on this Mac, which an install keeps working on when its window closes.
    let programs: LocalPrograms
    /// The Apple bridge the app carries, which This Mac and the plugins' pages show, and which keeps working when a
    /// page closes.
    let bridge: AppleBridge
    /// Decides every quit: the Quit command's, a quit Apple Event's (an update's relaunch is one) and any other
    /// `terminate(_:)` AppKit asks about.
    ///
    /// A quit asks about the programs' work first, then stops a sign-out and saves the text fields, then asks whether
    /// to quit anyway.
    @ObservationIgnored private(set) lazy var quitDecision = QuitDecision(
        text: unsavedText, flush: { [signOuts, unsavedText] in await signOuts.flush(unsavedText, reportShown: true) },
        signOutIsRunning: { [signOuts] in signOuts.isRunning },
        work: QuitDecision.Work(
            isUnderWay: { [programs] in programs.hasWorkToFinish },
            askToStop: { [programs] in
                guard let question = programs.quitQuestion else { return true }
                return await QuitAlerts.askToStopWork(question)
            },
            stop: { [programs] in await programs.stopWork() }),
        askQuitAnyway: QuitAlerts.askQuitAnyway)
    /// The setup window's steps: signing in, and setting up or claiming a Marfa.
    @ObservationIgnored private(set) lazy var setup = SetupFlow(
        programs: programs, services: setupServices, appName: bundleDisplayName)
    /// Whether the setup window is on screen, so the browser window does not open it a second time.
    var isSetupShown = false
    @ObservationIgnored private let links: ItemLinkRouter
    /// The panel Search Items and Quick Add show over another app, for the Marfa open now.
    @ObservationIgnored var anywherePanel: AnywherePanel?
    /// The parts made for the open copy.
    ///
    /// Whatever replaces or clears them stops the Marfa's model, so nothing reads a copy that has closed.
    @ObservationIgnored private var composed: (copy: WorkingCopy, shell: Shell, owner: OwnerSurface?)? {
        didSet {
            oldValue?.shell.marfa.stop()
            oldValue?.owner?.close()
            closeWatch?.cancel()
            closeWatch = nil
        }
    }
    /// Stops the model of the copy in ``composed`` when the connection closes that copy by itself.
    @ObservationIgnored private var closeWatch: Task<Void, Never>?
    @ObservationIgnored private var fileCacheWatch: Task<Void, Never>?
    @ObservationIgnored private var exportSchedule: Task<Void, Never>?
    private let defaults: UserDefaults
    private let bundleIdentifier: String
    // periphery:ignore - Only a Release build reads it, which the index does not hold.
    private let keychainAccessGroup: String?

    static let lastAddressKey = "lastAddress"
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "MarfaBrowser", category: "App")

    init(
        environment: [String: String] = ProcessInfo.processInfo.environment, bundle: Bundle = .main,
        defaults: UserDefaults
    ) {
        self.defaults = defaults
        let unsavedText = UnsavedText()
        self.unsavedText = unsavedText
        editorReports = UnkeptTextReports(unsavedText: unsavedText)
        bundleIdentifier = bundle.bundleIdentifier ?? "app"
        keychainAccessGroup = bundle.object(forInfoDictionaryKey: "KeychainAccessGroup") as? String
        preferences = AppPreferences(defaults: defaults)
        links = ItemLinkRouter(navigation: navigation, defaults: defaults)
        shortcuts = ShortcutStore(catalog: commands, defaults: defaults)
        appIcon = AppIconStore(defaults: defaults)

        #if !DEBUG
        updater = AppUpdater.standard(info: bundle.infoDictionary, defaults: defaults)
        #else
        updater = nil
        #endif

        #if DEBUG
        // A Debug build installs Marfa only into the test root `MARFA_INSTALL_TEST_ROOT` names, never the person's own,
        // and runs the bridge only in the test home, as its own child.
        programs = LocalPrograms.inTestRoot(environment: environment, records: defaults)
        bridge = AppleBridge.inTestHome(environment: environment, appName: Self.displayName(of: bundle))
        #else
        programs = LocalPrograms.onThisMac(records: defaults)
        bridge = AppleBridge.onThisMac(appName: Self.displayName(of: bundle))
        #endif

        #if DEBUG
        // A Debug build signs in with the key from `MARFA_API_URL` and `MARFA_API_KEY` when they name a Marfa, and
        // otherwise through the browser into a sign-in it keeps only while it runs.
        do {
            connection = try Connection.fromEnvironment(
                environment, stores: stores, fileCacheLimit: preferences.fileCacheLimit)
        } catch {
            problem = Connection.reason(for: error)
        }
        #endif
        if let connection {
            startOpening(connection)
        } else if problem == nil, let last = defaults.string(forKey: Self.lastAddressKey) {
            try? connect(to: last)
        }
        watchFileCacheLimit()
        let account = account
        exportSchedule = Task { await account.runSchedule() }
        let bridge = bridge
        Task { await bridge.turnOnAtLaunch() }
        Task.detached(priority: .utility) { MarfaShellBackend.removeLeftoverFiles() }

        links.context = AppLinkContext(root: self)
        appIcon.applyChoice()
        startAnywhereShortcuts()
        #if !DEBUG
        // A Debug build never offers to take `marfa://` links from the installed app.
        links.defaultOffer.offerOnFirstLaunch()
        #endif
    }

    /// Gives the connection each file cache limit the person chooses in Settings, so it applies to the open Marfa at once.
    private func watchFileCacheLimit() {
        let preferences = preferences
        fileCacheWatch = Task { [weak self] in
            for await limit in Observations({ @MainActor in preferences.fileCacheLimit }) {
                await self?.connection?.setFileCacheLimit(limit)
            }
        }
    }

    /// Why a link opened nothing, and the offer to open links in this app.
    var linkRouter: ItemLinkRouter { links }

    /// Acts on a URL the system asked the app to open, such as a `marfa://` link.
    ///
    /// This is the one call every incoming URL goes through.
    func open(url: URL) {
        links.handle(url)
    }

    /// What a browser window or an item window draws an open Marfa from.
    struct Shell {
        /// What every browser window, item window and the panel over another app share for the open Marfa.
        let marfa: MarfaModel
        /// How the copy's sync stands, which the status popover and the Account pane show.
        let sync: SyncStatus
    }

    /// The parts of the open Marfa's windows, once it is open, made once for each open copy.
    ///
    /// It reads the connection's state, so a window that reads it draws again when the copy opens, closes or is
    /// replaced, and no window keeps the parts of a copy that has closed.
    var shell: Shell? {
        guard let connection, let opened = connection.opened else {
            composed = nil
            return nil
        }
        return shell(for: connection, instance: opened.instance, driver: opened.driver)
    }

    private func shell(for connection: Connection, instance: Connection.Instance, driver: CopyDriver) -> Shell {
        let copy = driver.copy
        if let composed, composed.copy === copy { return composed.shell }
        let data = MarfaData(copy: copy, keeper: driver, server: connection.server)
        let documents = data.documents
        let unsavedText = unsavedText
        let shortcuts = shortcuts
        let (preferences, navigation, editorReports) = (preferences, navigation, editorReports)
        let editorLinks = WorkingCopyLinks(copy: copy)
        let backend = MarfaShellBackend(instanceID: instance.id, address: instance.address, data: data)
        let owner = connection.server.map { server in
            OwnerSurface(
                server: server, held: connection.permissions.held, scopes: connection.permissions.scopes,
                instanceID: instance.id, clientID: connection.clientID,
                instanceHost: instance.address.host() ?? instance.address.absoluteString,
                unsaved: unsavedText, navigation: navigation, sync: data.sync,
                types: { try await copy.catalog.fromServer().itemTypes },
                heldTypes: { try await copy.catalog.itemTypes() },
                typeCounts: { everyState in
                    try await backend.typeCounts(for: ItemQuery(filters: ListFilters(allStates: everyState)))
                },
                tags: { try await backend.tagReading() },
                itemTitles: { ids in
                    let items = try await copy.items.get(ids, includingBin: true).rows
                    return Dictionary(items.map { ($0.id, $0.title ?? "") }, uniquingKeysWith: { first, _ in first })
                },
                folders: MarfaFolders(server: server),
                thisMacHost: ThisMacHost(
                    programs: programs,
                    control: { [weak connection] in
                        ServerControl(
                            server: connection?.server ?? server, address: instance.address, instanceID: instance.id)
                    }, hostName: computerName, appName: bundleDisplayName),
                bridge: bridge,
                signOut: { [weak self] in await self?.signOut() },
                signInAgain: { [weak self] session in await self?.allowMore(using: session) })
        }
        let services = BrowserServices(
            listings: data, unsavedText: unsavedText, navigation: navigation,
            preferences: preferences, commands: commands,
            panes: PaneProviders(
                editor: {
                    ItemEditor.pane(
                        for: $0, heading: $1, documents: documents, unsavedText: unsavedText, preferences: preferences,
                        navigation: navigation, links: editorLinks, reports: editorReports)
                },
                yourMarfa: { [weak self] section in
                    if section == .thisMac, let self {
                        return AnyView(
                            ThisMacPage(
                                programs: programs, context: thisMacContext(connection, instance), bridge: bridge))
                    }
                    return owner?.pane(for: section) ?? OwnerPages.placeholder(for: section)
                },
                yourMarfaPlaces: OwnerPages.places,
                yourMarfaCounts: { owner?.sectionCounts ?? [:] }),
            changes: data.changes, instanceHost: instance.address.host(),
            shortcut: { shortcuts.shortcut(for: $0) })
        let marfa = MarfaModel(services: services, backend: backend, defaults: defaults)
        marfa.start()
        let shell = Shell(marfa: marfa, sync: data.sync)
        composed = (copy, shell, owner)
        closeWatch = Task { [weak connection] in
            for await isOpen in Observations({ @MainActor in connection?.opened?.copy === copy }) where !isOpen {
                marfa.stop()
                return
            }
        }
        return shell
    }

    /// Saves every text field, then closes the Marfa and forgets its address, so a Release build asks for one again.
    ///
    /// A sign-out that is asking is answered Stay Signed In first. A field that cannot keep its text stops this, and
    /// ``unsavedProblem`` says which.
    func disconnect() async {
        guard await flushText() else { return }
        closeAnywherePanel()
        await connection?.close()
        connection = nil
        composed = nil
        defaults.removeObject(forKey: Self.lastAddressKey)
    }

    /// Signs out of the Marfa without dropping text or a change.
    ///
    /// The connection decides what to ask about changes the Marfa has not taken, and ``signOutPrompt`` shows it, takes
    /// the person's choice and, when the app stays signed in for a reason the person did not choose, says why under
    /// Not Signed Out. When it signs out and leaves something behind (changes kept on this Mac, a discarded new item on
    /// the Marfa, or a sign-in the Marfa did not confirm ending), it says so under Signed Out.
    func signOut() async {
        guard let connection else { return }
        if case .signedOut? = await signOuts.signOut(connection, flushing: unsavedText) {
            composed = nil
            closeAnywherePanel()
        }
    }

    /// Signs in again through `session`, so the owner can allow what a page asked for.
    ///
    /// The pages then take the credential the sign-in gives. A sign-in that does not finish leaves the pages as they
    /// were, with their notice.
    private func allowMore(using session: WebAuthenticationSession) async {
        guard let connection else { return }
        do {
            try await connection.allowMore(using: session, flushing: unsavedText)
        } catch {
            Self.log.info("Signing in again to allow more did not finish.")
            return
        }
        guard let server = connection.server else { return }
        composed?.owner?.renew(
            server: server, held: connection.permissions.held, scopes: connection.permissions.scopes,
            clientID: connection.clientID)
    }

    /// Quits, from the app's own Quit command or a quit sent as an Apple Event (the Dock, a logout, a script, an
    /// update's Install and Relaunch), so the text fields save and the person is asked before any window asks.
    ///
    /// SwiftUI asks a window's dismissal dialog at the start of `terminate(_:)`, and a Close there quits with no flush.
    /// Starting the quit sets `quitting` first, which keeps that dialog away once the editor has drawn again with it.
    ///
    /// The quit is decided before `terminate(_:)`, in a task of its own, so nothing waits inside the job that asked: a
    /// Command-Q in the editor's page arrives inside WebKit's handling of a message, where the page's answer to the
    /// flush can never come. And `terminate(_:)` is called only to quit: after Don't Quit, AppKit's wait for the
    /// delegate's later reply never ended, and it took every quit after it.
    ///
    /// `terminate(_:)` runs from a timer set once the run loop is about to wait, after the windows have drawn with
    /// `quitting`. When it returns, something stopped the quit before the delegate was asked, such as a sheet that
    /// refuses it. A quit asked for while one is under way starts nothing, and `answer` hears the first quit's
    /// decision.
    ///
    /// - Parameter answer: Told once whether the app quits: no at Don't Quit or when `terminate(_:)` returns, and yes
    ///   from `applicationWillTerminate(_:)`.
    func quit(answer: (@MainActor (Bool) -> Void)? = nil) {
        let decision = quitDecision
        guard decision.start(answer: answer) else { return }
        Task {
            guard await decision.decide() else { return }
            let drawn = CFRunLoopObserverCreateWithHandler(
                nil, CFRunLoopActivity.beforeWaiting.rawValue, false, CFIndex.max
            ) { _, _ in
                let terminate = Timer(timeInterval: 0, repeats: false) { _ in
                    MainActor.assumeIsolated {
                        NSApp.terminate(nil)
                        Self.log.error("A quit the person chose was stopped before the app was asked.")
                        decision.terminateReturned()
                    }
                }
                RunLoop.main.add(terminate, forMode: .common)
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), drawn, .commonModes)
        }
    }

    /// Clears the note about text that could not be kept, once the person has read it.
    func dismissUnsavedProblem() {
        unsavedProblem = nil
    }

    /// Asks every text field to save, and says whether all kept their text.
    func flushText() async -> Bool {
        let report = await signOuts.flush(unsavedText, reportShown: true)
        unsavedProblem = report.canProceed ? nil : Self.words(for: report)
        return report.canProceed
    }

    /// The words that say which text fields could not keep their text.
    static func words(for report: FlushReport) -> String {
        StayReason.textNotKept(report).words ?? ""
    }

    private var stores: StoreLocation {
        StoreLocation.applicationSupport(bundleIdentifier: bundleIdentifier)
    }

    /// What the app asks the Marfa for at sign-in: everything an owner can do, which the pages for looking after the
    /// Marfa need.
    private func client(redirect: URL?) -> Authorization.Client {
        .owner(name: bundleDisplayName, redirect: redirect)
    }

    private var bundleDisplayName: String {
        Self.displayName(of: .main)
    }

    private static func displayName(of bundle: Bundle) -> String {
        bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? bundle.bundleIdentifier ?? "app"
    }

    /// Where a sign-in through the browser is kept: the keychain for a Release build, and memory for a Debug build,
    /// which never reaches the login keychain.
    private var keychain: Keychain {
        #if DEBUG
        .memory
        #else
        AppKeychain.keychain(accessGroup: keychainAccessGroup)
        #endif
    }

    /// Makes the connection to the Marfa at `text`, remembers the address and starts opening it.
    ///
    /// - Throws: `AddressProblem` when `text` is not an address the app can use, with the reason to show.
    func connect(to text: String) throws(AddressProblem) {
        startOpening(try connection(to: MarfaAddress.parse(text)))
    }

    /// Starts opening `connection` before this returns, so at launch the copy opens while the first window is made.
    private func startOpening(_ connection: Connection) {
        Task.immediate { await connection.open() }
    }

    /// Makes the connection to the Marfa at `address` and remembers the address, without opening it.
    private func connection(to address: URL) throws(AddressProblem) -> Connection {
        guard let redirect = AppKeychain.redirect(bundleIdentifier: bundleIdentifier) else { throw .notAnAddress }
        defaults.set(address.absoluteString, forKey: Self.lastAddressKey)
        let connection = Connection(
            address: address,
            method: .browser(client(redirect: redirect), keychain: keychain, service: bundleIdentifier),
            stores: stores, fileCacheLimit: preferences.fileCacheLimit)
        problem = nil
        self.connection = connection
        return connection
    }

    // MARK: The setup window

    /// What the setup window asks of the rest of the app.
    private var setupServices: SetupServices {
        var services = SetupServices(
            check: { await Self.check($0) },
            signIn: { [weak self] request, session in
                await self?.signIn(request, session: session) ?? .canceled
            },
            isInApplications: {
                LocalPrograms.isInApplications(
                    Bundle.main.bundleURL, home: FileManager.default.homeDirectoryForCurrentUser)
            },
            closeMarfa: { [weak self] in await self?.closeForAnotherMarfa() })
        let unsavedText = unsavedText
        services.isQuitting = { unsavedText.quitting }
        services.showMarfa = { [weak self] in self?.showBrowserWindow() }
        return services
    }

    /// Reads what answers at a typed address, before anything is kept.
    nonisolated static func check(_ text: String) async -> AddressAnswer {
        do {
            let address = try MarfaAddress.parse(text)
            let server = try Server(url: address, key: "")
            return .checked(address, await server.checkAddress())
        } catch let problem as AddressProblem {
            return .notAnAddress(problem.description)
        } catch {
            return .notAnAddress(AddressProblem.notAnAddress.description)
        }
    }

    /// Signs in to the Marfa a setup step names, through the browser: first closing another Marfa that is open, saving
    /// its text.
    private func signIn(_ request: SignInRequest, session: WebAuthenticationSession) async -> SignInOutcome {
        let target: Connection
        if let connection, !connection.usesKey, connection.address.absoluteString == request.address.absoluteString {
            target = connection
        } else {
            if let problem = await closeForAnotherMarfa() { return .failed(problem) }
            do throws(AddressProblem) {
                target = try connection(to: request.address)
            } catch {
                return .failed(error.description)
            }
        }
        let result =
            switch request {
            case .signIn: await target.signIn(using: session)
            case .setupLink(_, let link): await target.signIn(throughSetupLink: link, using: session)
            }
        switch result {
        case .opened: return .opened
        case .canceled: return .canceled
        case .busy: return .busy
        case .denied: return .denied
        case .failed(let reason): return .failed(reason)
        }
    }

    /// Closes the Marfa open now, saving its text first, so another can be opened: `nil` once it closed, or why not.
    private func closeForAnotherMarfa() async -> String? {
        guard connection != nil else { return nil }
        await disconnect()
        return connection == nil ? nil : unsavedProblem ?? ""
    }

    /// What This Mac needs: the open Marfa, to make and delete its connector host and to update it when it is this Mac's,
    /// and how to close it before it is removed.
    private func thisMacContext(_ connection: Connection, _ instance: Connection.Instance) -> ThisMacContext {
        ThisMacContext(
            control: connection.server.map {
                ServerControl(server: $0, address: instance.address, instanceID: instance.id)
            },
            closeOpenMarfa: { [weak self] in await self?.closeForAnotherMarfa() }, appName: bundleDisplayName,
            hostName: computerName)
    }

    /// This Mac's name as Sharing settings sets it, which names a connector host the app installs.
    @ObservationIgnored private lazy var computerName: String =
        SCDynamicStoreCopyComputerName(nil, nil) as String? ?? ProcessInfo.processInfo.hostName

    /// Brings a browser window forward, opening one when none is open.
    private func showBrowserWindow() {
        if let window = browserWindows.window(ordered: NSApp.orderedWindows) {
            window.makeKeyAndOrderFront(nil)
        } else {
            browserWindows.open()
        }
    }
}
