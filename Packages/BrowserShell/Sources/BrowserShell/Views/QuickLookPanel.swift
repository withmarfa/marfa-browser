import AppKit
import QuickLookUI
import SwiftUI

extension View {
    /// Shows the system's Quick Look panel over this window while `quickLook` shows, with its preview, and hands the
    /// panel's keys to the list.
    func quickLookPanel(_ quickLook: QuickLook) -> some View {
        background(QuickLookPanel(quickLook: quickLook, isShown: quickLook.isShown, preview: quickLook.preview))
    }
}

/// Puts the window's Quick Look in the responder chain, where the shared panel looks for what controls it.
///
/// SwiftUI's `quickLookPreview(_:)` shows one file and keeps the arrows for itself, so the list could not move under it.
private struct QuickLookPanel: NSViewRepresentable {
    let quickLook: QuickLook
    let isShown: Bool
    let preview: QuickLook.Preview?

    func makeNSView(context: Context) -> QuickLookHostView {
        QuickLookHostView(controller: context.coordinator)
    }

    func updateNSView(_ view: QuickLookHostView, context: Context) {
        context.coordinator.update(quickLook: quickLook, isShown: isShown, preview: preview)
    }

    static func dismantleNSView(_ view: QuickLookHostView, coordinator: QuickLookController) {
        coordinator.windowWent()
    }

    func makeCoordinator() -> QuickLookController { QuickLookController() }
}

/// A view that joins its window's responder chain through the controller it holds.
final class QuickLookHostView: NSView {
    private let controller: QuickLookController

    init(controller: QuickLookController) {
        self.controller = controller
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        controller.join(window)
    }
}

/// The controller the shared Quick Look panel finds after the window in the responder chain: the panel's data source
/// and delegate while it shows this window's preview.
@MainActor
final class QuickLookController: NSResponder, @preconcurrency QLPreviewPanelDataSource,
    @preconcurrency QLPreviewPanelDelegate
{
    private weak var window: NSWindow?
    private var quickLook: QuickLook?
    private var preview: QuickLook.Preview?
    private var isControlling = false
    private var closing: (any NSObjectProtocol)?

    /// Joins the responder chain of `window`, just after the window, and leaves the chain of any window before.
    ///
    /// SwiftUI can keep the view after its window closes, so the close itself ends the window's Quick Look.
    func join(_ window: NSWindow?) {
        guard window !== self.window else { return }
        leave()
        guard let window else { return }
        nextResponder = window.nextResponder
        window.nextResponder = self
        self.window = window
        closing = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.windowWent() }
        }
    }

    /// Leaves the window's responder chain, closing the panel while it shows this window's preview.
    ///
    /// Another responder can have joined after the window since, so the one before this controller takes its place.
    func leave() {
        if isControlling, let panel = QLPreviewPanel.shared(), panel.isVisible { panel.orderOut(nil) }
        if let closing { NotificationCenter.default.removeObserver(closing) }
        closing = nil
        guard let window else { return }
        var before: NSResponder? = window
        while let responder = before, responder.nextResponder !== self { before = responder.nextResponder }
        before?.nextResponder = nextResponder
        nextResponder = nil
        self.window = nil
    }

    /// Ends the window's Quick Look as the window goes, so a file still coming never opens it.
    func windowWent() {
        let controlled = isControlling
        leave()
        quickLook?.close()
        guard controlled else { return }
        // The panel ignores being ordered out while the window it shows for is still closing.
        Task { @MainActor in
            guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.isVisible
            else { return }
            panel.orderOut(nil)
        }
    }

    func update(quickLook: QuickLook, isShown: Bool, preview: QuickLook.Preview?) {
        self.quickLook = quickLook
        let changed = preview != self.preview
        self.preview = preview
        guard let panel = QLPreviewPanel.shared() else { return }
        if isShown {
            if !panel.isVisible {
                window?.makeKey()
                panel.makeKeyAndOrderFront(nil)
            } else if !isControlling {
                // The panel shows for another window, so it looks again for what controls it, from this one.
                window?.makeKey()
                panel.updateController()
            } else if changed {
                panel.reloadData()
            }
        } else if isControlling, panel.isVisible {
            panel.orderOut(nil)
        }
    }

    // MARK: The panel's controller

    // The panel calls these on the main thread, though AppKit declares them on every object, unisolated.
    nonisolated override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        MainActor.assumeIsolated { quickLook?.isShown == true }
    }

    nonisolated override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            isControlling = true
            panel.dataSource = self
            panel.delegate = self
            panel.reloadData()
        }
    }

    nonisolated override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            isControlling = false
            panel.dataSource = nil
            panel.delegate = nil
            // The panel closed by itself, from its own button, or another window took it.
            guard quickLook?.isShown == true else { return }
            quickLook?.close()
            // A window with no Quick Look of its own takes the panel and leaves it showing nothing.
            Task { @MainActor in
                guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.isVisible,
                    panel.currentController == nil
                else { return }
                panel.orderOut(nil)
            }
        }
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { preview == nil ? 0 : 1 }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        guard let preview else { return nil }
        return PreviewItem(preview)
    }

    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard let event, event.type == .keyDown, let quickLook, let key = event.charactersIgnoringModifiers?.first
        else { return false }
        return quickLook.press(
            ListKeys.action(
                for: KeyEquivalent(key), characters: event.characters ?? "",
                modifiers: EventModifiers(event.modifierFlags), isRepeat: event.isARepeat, grid: quickLook.grid))
    }
}

/// One item as the panel shows it: its file, or nothing with its name for an item with no file.
private final class PreviewItem: NSObject, QLPreviewItem {
    let previewItemURL: URL?
    let previewItemTitle: String?

    init(_ preview: QuickLook.Preview) {
        previewItemURL = preview.url
        previewItemTitle = preview.title.isEmpty ? nil : preview.title
    }
}

extension EventModifiers {
    /// The modifier keys of an AppKit event.
    init(_ flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.shift) { insert(.shift) }
        if flags.contains(.control) { insert(.control) }
        if flags.contains(.option) { insert(.option) }
        if flags.contains(.command) { insert(.command) }
    }
}
