import Observation
import SwiftUI

/// Which browser window a link goes to.
///
/// SwiftUI sends a URL to the first open scene that prefers to handle it, and only then to one that allows it. It does
/// not say which of several open scenes is first, so this names one: the browser window the person used last. Item
/// windows never register here, so a link never lands in one, even while one is in front.
@MainActor @Observable
public final class LinkWindows {
    /// The strings SwiftUI compares an incoming URL against: `*` matches every URL.
    public struct Events: Equatable, Sendable {
        public let preferring: Set<String>
        public let allowing: Set<String>
    }

    /// The open browser windows, the one used last at the end.
    private var order: [UUID] = []

    public init() {}

    /// What a browser window tells SwiftUI it handles.
    ///
    /// Every browser window allows any link, so one is found even before the window used last is known. Only the window
    /// used last prefers links, which makes SwiftUI choose it over the others.
    public func events(for window: UUID) -> Events {
        Events(preferring: order.last == window ? ["*"] : [], allowing: ["*"])
    }

    /// Notes that a browser window is open, behind any window the person has used already.
    public func appeared(_ window: UUID) {
        guard !order.contains(window) else { return }
        order.insert(window, at: 0)
    }

    /// Notes that the person is using a browser window.
    public func activated(_ window: UUID) {
        order.removeAll { $0 == window }
        order.append(window)
    }

    /// Forgets a browser window that has closed.
    public func closed(_ window: UUID) {
        order.removeAll { $0 == window }
    }
}

extension View {
    /// Makes this browser window one that takes `marfa://` links.
    ///
    /// Put it on the browser window's content, never on an item window's. A link then opens in the browser window the
    /// person used last, and opens a new browser window only when none is open.
    public func takesItemLinks(_ windows: LinkWindows) -> some View {
        modifier(TakesItemLinks(windows: windows))
    }
}

private struct TakesItemLinks: ViewModifier {
    let windows: LinkWindows
    @State private var window = UUID()
    @Environment(\.appearsActive) private var appearsActive

    func body(content: Content) -> some View {
        let events = windows.events(for: window)
        content
            .handlesExternalEvents(preferring: events.preferring, allowing: events.allowing)
            .onAppear {
                windows.appeared(window)
                if appearsActive { windows.activated(window) }
            }
            .onChange(of: appearsActive) { _, active in
                if active { windows.activated(window) }
            }
            .onDisappear { windows.closed(window) }
    }
}
