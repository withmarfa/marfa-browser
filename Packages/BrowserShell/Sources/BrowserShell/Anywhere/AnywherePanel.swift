import BrowserCore
import BrowserDesign
import Observation
import SwiftUI

/// Shows a part floating over the app in front, with the keyboard in it, and takes it down.
///
/// ``FloatingPanel`` does it for the app. A test gives its own, so it never opens a window.
@MainActor
public protocol FloatingPanelHosting: AnyObject {
    /// Shows `root` over the app in front and gives it the keyboard; with the panel already up, brings it to the front.
    ///
    /// - Parameters:
    ///   - escape: Esc that reached the panel past its content.
    ///   - leave: The panel lost the keyboard, such as to a click in another app.
    func show(_ root: AnyView, escape: @escaping @MainActor () -> Void, leave: @escaping @MainActor () -> Void)

    /// Takes the panel down.
    ///
    /// - Parameter returningKeyboard: Whether the app the person was in gets the keyboard back, as it does when the
    ///   person is done; not when the browser is brought forward instead.
    func close(returningKeyboard: Bool)
}

/// Search Items and Quick Add from another app: the palette or Quick Add in a small panel of its own over that app,
/// with no browser window brought forward.
///
/// It holds a shell model of its own with no window, so the palette and Quick Add work as they do in a window, through
/// their own entry points: ``ShellModel/openPalette(_:)`` and ``ShellModel/showQuickAdd(type:)``. What a window would do
/// is handed to a browser window: opening an item and the palette's commands bring Marfa Browser forward, and a
/// problem is told there. Quick Add's text is registered with ``UnsavedText`` as in a window. The panel closes when
/// its part does, after Add or Esc, and gives the keyboard back to the app the person was in.
@MainActor
public final class AnywherePanel {
    /// What the panel holds now.
    public enum Content: Hashable, Sendable {
        case palette
        case quickAdd
    }

    let shell: ShellModel
    /// Whether the panel is up.
    public private(set) var isShown = false

    private let host: any FloatingPanelHosting
    private let backend: any ShellBackend
    private let decorate: @MainActor (AnyView) -> AnyView
    private var catalogRead = false
    private var watch: Task<Void, Never>?

    /// - Parameters:
    ///   - host: What shows the panel; ``FloatingPanel`` where none is given.
    ///   - decorate: Gives the panel's content the app's appearance, as each window's content has it.
    ///   - bringForward: Brings a browser window of Marfa Browser forward, opening one when there is none.
    public init(
        services: BrowserServices, backend: any ShellBackend, setAside: SetAsideChanges,
        host: (any FloatingPanelHosting)? = nil, decorate: @escaping @MainActor (AnyView) -> AnyView = { $0 },
        defaults: UserDefaults = .standard, bringForward: @escaping @MainActor () -> Void
    ) {
        shell = ShellModel(services: services, backend: backend, setAside: setAside, defaults: defaults)
        shell.showsPages = false
        self.host = host ?? FloatingPanel()
        self.backend = backend
        self.decorate = decorate
        let navigation = services.navigation
        shell.elsewhere = ShellElsewhere(
            open: { [weak self] id, opening in
                self?.handOver(bringForward) { navigation.open(id, as: opening) }
            },
            tell: { [weak self] problem in
                self?.handOver(bringForward) { navigation.tell(problem) }
            },
            searchCommands: { [weak self] in
                self?.handOver(bringForward) { navigation.askForPalette(.commands) }
            })
        let shell = shell
        watch = Task { [weak self] in
            for await shows in Observations({ @MainActor in shell.quickAdd != nil || shell.palette.isShown }) {
                if !shows { self?.contentEnded() }
            }
        }
    }

    isolated deinit {
        watch?.cancel()
    }

    /// Whether this panel works on the Marfa that `backend` reaches; the app makes a new panel for another Marfa.
    public func serves(_ backend: any ShellBackend) -> Bool {
        (backend as AnyObject) === (self.backend as AnyObject)
    }

    /// What the panel shows, or `nil` when nothing does.
    public var content: Content? {
        if shell.quickAdd != nil { return .quickAdd }
        if shell.palette.isShown { return .palette }
        return nil
    }

    /// Search Items: the palette on items, empty, as in a window.
    ///
    /// Quick Add holding words stays instead, as it does in a window, so nothing typed goes without the person's choice.
    public func showSearch() {
        shell.openPalette(.items)
        present()
        Task { await readCatalog(again: true) }
    }

    /// Quick Add, for a new item of the type it would make in a window.
    ///
    /// It reads the Marfa's types first the first time, since Quick Add offers them from the start.
    public func showQuickAdd() async {
        await readCatalog(again: false)
        shell.showQuickAdd()
        present()
    }

    /// Takes the panel down with its part, as the app does when the Marfa it works on closes or changes.
    ///
    /// Quick Add holding words, or adding, lets go as when a window's Quick Add goes: an Add under way finishes, and
    /// what was typed is reported with its text, never added. An empty Quick Add closes keeping nothing.
    public func close() {
        if let quickAdd = shell.quickAdd {
            if quickAdd.holdsWords || quickAdd.isAdding {
                quickAdd.disappear()
                shell.dropQuickAdd()
            } else {
                quickAdd.cancel()
            }
        }
        shell.palette.hide(fading: false)
        contentEnded()
    }

    private func readCatalog(again: Bool) async {
        guard again || !catalogRead else { return }
        catalogRead = true
        await shell.loadCatalog()
    }

    private func present() {
        guard content != nil else { return }
        isShown = true
        host.show(
            decorate(AnyView(AnywherePanelRoot(shell: shell))),
            escape: { [weak self] in self?.escape() },
            leave: { [weak self] in self?.leave() })
    }

    /// Esc that reached the panel past its part: the part's own Esc.
    private func escape() {
        if let quickAdd = shell.quickAdd {
            _ = quickAdd.press(.escape)
        } else {
            shell.palette.escape()
        }
    }

    /// The panel lost the keyboard: the palette closes, and Quick Add closes only while it holds nothing typed.
    private func leave() {
        if let quickAdd = shell.quickAdd {
            quickAdd.clickedOutside()
        } else {
            shell.palette.hide(fading: true)
        }
    }

    /// The part closed, after Add, Esc or a click away: the panel goes and the keyboard goes back.
    private func contentEnded() {
        guard isShown, content == nil else { return }
        isShown = false
        host.close(returningKeyboard: true)
    }

    /// Hands something to a browser window: the panel goes once its part has, and Marfa Browser comes forward.
    private func handOver(_ bringForward: @MainActor () -> Void, _ request: () -> Void) {
        if isShown, content == nil {
            isShown = false
            host.close(returningKeyboard: false)
        }
        bringForward()
        request()
    }
}

/// The panel's content: Quick Add or the palette, each as wide as in a window, with room round it for its shadow.
struct AnywherePanelRoot: View {
    let shell: ShellModel

    var body: some View {
        Group {
            if let quickAdd = shell.quickAdd {
                QuickAddView(model: quickAdd)
                    .scaledFrame(width: PartSize.quickAdd)
            } else if shell.palette.isShown {
                PaletteView(model: shell, listHeight: .infinity)
                    .scaledFrame(width: PartSize.palette)
            }
        }
        .padding(.horizontal, ShadowToken.command.blur)
        .padding(.top, ShadowToken.command.blur)
        .padding(.bottom, ShadowToken.command.blur + ShadowToken.command.offset)
        .fixedSize()
    }
}
