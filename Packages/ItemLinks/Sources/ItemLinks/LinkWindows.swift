import BrowserCore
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

    /// The open browser windows, in the order the person used them.
    public let order = WindowOrder()

    public init() {}

    /// What a browser window tells SwiftUI it handles.
    ///
    /// Every browser window allows any link, so one is found even before the window used last is known. Only the window
    /// used last prefers links, which makes SwiftUI choose it over the others.
    public func events(for window: UUID) -> Events {
        Events(preferring: order.last == window ? ["*"] : [], allowing: ["*"])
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

    func body(content: Content) -> some View {
        let events = windows.events(for: window)
        content
            .handlesExternalEvents(preferring: events.preferring, allowing: events.allowing)
            .tracksWindow(in: windows.order, as: window)
    }
}
