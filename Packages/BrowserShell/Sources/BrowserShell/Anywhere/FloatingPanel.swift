import AppKit
import BrowserDesign
import SwiftUI

/// A small panel of its own that floats over the app in front and takes the keyboard without bringing Marfa Browser
/// forward, so the app the person was in stays the active one.
///
/// It is a non-activating `NSPanel` on every Space, over full-screen apps too, with no frame and no shadow of its own:
/// its content draws its own ground, corners and shadow, on clear ground that lets clicks through. Its top stays where
/// it opened, 12% down the screen the pointer is on, while its content grows and shrinks below it.
@MainActor
public final class FloatingPanel: FloatingPanelHosting {
    private var panel: KeyPanel?
    private var resizeObserver: (any NSObjectProtocol)?
    private var resignObserver: (any NSObjectProtocol)?
    /// Where the panel's top edge stays.
    private var top: CGFloat = 0
    /// The app the person was in when the panel opened, which gets the keyboard back.
    private var previousApp: NSRunningApplication?

    public init() {}

    public func show(
        _ root: AnyView, escape: @escaping @MainActor () -> Void, leave: @escaping @MainActor () -> Void
    ) {
        if let panel {
            panel.makeKeyAndOrderFront(nil)
            return
        }
        let front = NSWorkspace.shared.frontmostApplication
        previousApp = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front

        let host = NSHostingController(rootView: root)
        host.sizingOptions = [.preferredContentSize]
        host.view.wantsLayer = true
        host.view.layer?.backgroundColor = .clear
        // Made non-activating from the start: the window server takes the panel's activation behaviour when it is made.
        let panel = KeyPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentViewController = host
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.onEscape = escape

        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let room = screen?.visibleFrame ?? .zero
        let size = host.view.fittingSize
        top = room.maxY - (room.height * PartSize.paletteTop).rounded() + ShadowToken.command.blur
        let left = (room.midX - size.width / 2).rounded()
        panel.setFrame(NSRect(x: left, y: top - size.height, width: size.width, height: size.height), display: false)

        resizeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification, object: panel, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.keepTop() }
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
        ) { _ in
            MainActor.assumeIsolated { leave() }
        }
        self.panel = panel
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.alphaValue = reduceMotion ? 1 : 0
        panel.makeKeyAndOrderFront(nil)
        if !reduceMotion {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Motion.fadeDuration
                panel.animator().alphaValue = 1
            }
        }
    }

    public func close(returningKeyboard: Bool) {
        guard let panel else { return }
        for observer in [resizeObserver, resignObserver].compactMap(\.self) {
            NotificationCenter.default.removeObserver(observer)
        }
        resizeObserver = nil
        resignObserver = nil
        self.panel = nil
        panel.orderOut(nil)
        panel.contentViewController = nil
        // A non-activating panel leaves the app in front active, so its window takes the keyboard back as the panel
        // goes. Only when something made Marfa Browser active meanwhile is the app the person was in asked back.
        if returningKeyboard, NSApp.isActive, let previousApp, !previousApp.isTerminated {
            NSApp.yieldActivation(to: previousApp)
            previousApp.activate()
        }
        previousApp = nil
    }

    /// Moves the panel so its top stays put while its content changes height.
    private func keepTop() {
        guard let panel, panel.frame.maxY != top else { return }
        panel.setFrameTopLeftPoint(NSPoint(x: panel.frame.minX, y: top))
    }
}

/// A panel that can take the keyboard though it has no title bar, and hands Esc that its content left to the model.
private final class KeyPanel: NSPanel {
    var onEscape: (@MainActor () -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}
