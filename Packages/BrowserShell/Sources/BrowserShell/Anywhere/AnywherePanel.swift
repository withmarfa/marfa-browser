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
/// It holds the palette and Quick Add of the open Marfa (``PaletteHost`` and ``QuickAddHost``), the same two a browser
/// window has, made from the Marfa's model that every window shares. They work as they do in a window, with no window
/// behind them: the palette has no commands mode and its Actions offer no Move to Bin, Quick Add offers no Add Text, and
/// what a window would do is handed to a browser window. Opening an item and the palette's commands bring Marfa Browser
/// forward, and a problem is told there. Quick Add's text is registered with ``UnsavedText`` as in a window. The panel
/// closes when its part does, after Add or Esc, and gives the keyboard back to the app the person was in.
@MainActor
public final class AnywherePanel {
    /// What the panel holds now.
    public enum Content: Hashable, Sendable {
        case palette
        case quickAdd
    }

    let paletteHost: PaletteHost
    let quickAddHost: QuickAddHost
    /// Whether the panel is up.
    public private(set) var isShown = false

    private let host: any FloatingPanelHosting
    private let marfa: MarfaModel
    private let decorate: @MainActor (AnyView) -> AnyView
    private var watch: Task<Void, Never>?

    /// The panel as its hosts' closures reach it, weakly, so the hosts, which it owns, keep no cycle.
    private final class Reference {
        weak var panel: AnywherePanel?
    }

    /// - Parameters:
    ///   - host: What shows the panel; ``FloatingPanel`` where none is given.
    ///   - decorate: Gives the panel's content the app's appearance, as each window's content has it.
    ///   - bringForward: Brings a browser window of Marfa Browser forward, opening one when there is none.
    public init(
        marfa: MarfaModel, host: (any FloatingPanelHosting)? = nil,
        decorate: @escaping @MainActor (AnyView) -> AnyView = { $0 }, bringForward: @escaping @MainActor () -> Void
    ) {
        let reference = Reference()
        let navigation = marfa.services.navigation
        let handOver: @MainActor (@MainActor () -> Void) -> Void = { request in
            reference.panel?.handOver(bringForward, request)
        }
        let tell: @MainActor (String) -> Void = { problem in handOver { navigation.tell(problem) } }
        let open: @MainActor (String, ItemOpening?) -> Void = { id, opening in
            marfa.recent.record(id)
            handOver { navigation.open(id, as: opening) }
        }
        let quickAdd = QuickAddHost(marfa: marfa, window: QuickAddHost.Window(open: open, tell: tell))
        quickAddHost = quickAdd
        paletteHost = PaletteHost(
            marfa: marfa, quickAdd: quickAdd,
            window: PaletteHost.Window(
                open: open, tell: tell, searchCommands: { handOver { navigation.askForPalette(.commands) } }))
        self.host = host ?? FloatingPanel()
        self.marfa = marfa
        self.decorate = decorate
        reference.panel = self
        let palette = paletteHost.palette
        watch = Task { [weak self] in
            for await shows in Observations({ @MainActor in quickAdd.quickAdd != nil || palette.isShown }) {
                if !shows { self?.contentEnded() }
            }
        }
    }

    isolated deinit {
        watch?.cancel()
    }

    /// Whether this panel works on `marfa`; the app makes a new panel for another Marfa.
    public func serves(_ marfa: MarfaModel) -> Bool {
        marfa === self.marfa
    }

    /// What the panel shows, or `nil` when nothing does.
    public var content: Content? {
        if quickAddHost.quickAdd != nil { return .quickAdd }
        if paletteHost.palette.isShown { return .palette }
        return nil
    }

    /// Search Items: the palette on items, empty, as in a window.
    ///
    /// Quick Add holding words stays instead, as it does in a window, so nothing typed goes without the person's choice.
    public func showSearch() {
        paletteHost.show(.items)
        present()
    }

    /// Quick Add, for a new item of the type it would make in a window.
    ///
    /// It waits for the Marfa's first read of its types, since Quick Add offers them from the start.
    public func showQuickAdd() async {
        await marfa.catalog.firstRead()
        quickAddHost.show()
        present()
    }

    /// Takes the panel down with its part, as the app does when the Marfa it works on closes or changes.
    ///
    /// Quick Add holding words, or adding, lets go as when a window's Quick Add goes: an Add under way finishes, and
    /// what was typed is reported with its text, never added. An empty Quick Add closes keeping nothing.
    public func close() {
        if let quickAdd = quickAddHost.quickAdd {
            if quickAdd.holdsWords || quickAdd.isAdding {
                quickAdd.disappear()
                quickAddHost.drop()
            } else {
                quickAdd.cancel()
            }
        }
        paletteHost.palette.hide(fading: false)
        contentEnded()
    }

    private func present() {
        guard content != nil else { return }
        isShown = true
        host.show(
            decorate(AnyView(AnywherePanelRoot(palette: paletteHost, quickAdd: quickAddHost))),
            escape: { [weak self] in self?.escape() },
            leave: { [weak self] in self?.leave() })
    }

    /// Esc that reached the panel past its part: the part's own Esc.
    private func escape() {
        if let quickAdd = quickAddHost.quickAdd {
            _ = quickAdd.press(.escape)
        } else {
            paletteHost.palette.escape()
        }
    }

    /// The panel lost the keyboard: the palette closes, and Quick Add closes only while it holds nothing typed.
    private func leave() {
        if let quickAdd = quickAddHost.quickAdd {
            quickAdd.clickedOutside()
        } else {
            paletteHost.palette.hide(fading: true)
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
    let palette: PaletteHost
    let quickAdd: QuickAddHost

    var body: some View {
        Group {
            if let model = quickAdd.quickAdd {
                QuickAddView(model: model)
                    .scaledFrame(width: PartSize.quickAdd)
            } else if palette.palette.isShown {
                PaletteView(host: palette, commands: nil, listHeight: .infinity)
                    .scaledFrame(width: PartSize.palette)
            }
        }
        .padding(.horizontal, ShadowToken.command.blur)
        .padding(.top, ShadowToken.command.blur)
        .padding(.bottom, ShadowToken.command.blur + ShadowToken.command.offset)
        .fixedSize()
    }
}
