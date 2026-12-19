import AppKit
import BrowserDesign
import SwiftUI
import TestSupport
import Testing

/// What VoiceOver is given for a view: the accessibility tree of a view in a window that is never shown.
@MainActor struct AccessibilityTree {
    /// One element of the tree.
    struct Node {
        let object: NSObject

        /// One of the element's accessibility attributes, read only where the element has it.
        private func attribute(_ key: String) -> Any? {
            object.responds(to: NSSelectorFromString(key)) ? object.value(forKey: key) : nil
        }

        var role: NSAccessibility.Role? { attribute("accessibilityRole") as? NSAccessibility.Role }

        /// What VoiceOver reads for the element's name: its label, or its title.
        var name: String {
            for key in ["accessibilityLabel", "accessibilityTitle"] {
                if let text = attribute(key) as? String, !text.isEmpty { return text }
            }
            return ""
        }

        var value: String { String(describing: attribute("accessibilityValue") ?? "") }

        var frame: CGRect { (attribute("accessibilityFrame") as? NSValue)?.rectValue ?? .zero }

        var help: String { (attribute("accessibilityHelp") as? String) ?? "" }

        var isEnabled: Bool { (attribute("isAccessibilityEnabled") as? Bool) ?? true }

        /// Whether VoiceOver can press the element.
        var isControl: Bool {
            guard let role else { return false }
            return [.button, .menuButton, .popUpButton, .checkBox, .radioButton, .disclosureTriangle].contains(role)
        }

        /// The element's children, which a SwiftUI container gives without conforming to `NSAccessibilityProtocol`.
        var children: [Any] {
            let children = NSSelectorFromString("accessibilityChildren")
            guard object.responds(to: children) else { return [] }
            return object.perform(children)?.takeUnretainedValue() as? [Any] ?? []
        }

        /// The text of the element's descendants, which shows what an unnamed control draws.
        var childText: String {
            children.compactMap { child in
                guard let object = child as? NSObject else { return nil }
                let node = Node(object: object)
                return [node.name, node.value, node.childText].filter { !$0.isEmpty }.joined(separator: " ")
            }.filter { !$0.isEmpty }.joined(separator: " / ")
        }

        /// Presses the element as VoiceOver's accessibility press does.
        @discardableResult
        func press() -> Bool {
            let selector = NSSelectorFromString("accessibilityPerformPress")
            guard object.responds(to: selector) else { return false }
            typealias Press = @convention(c) (AnyObject, Selector) -> Bool
            return unsafeBitCast(object.method(for: selector), to: Press.self)(object, selector)
        }
    }

    let host: NSView
    let window: NSWindow?

    /// Hosts `view` at `size` in a window that is never put on the screen, with accessibility on so the tree is built.
    init(_ view: some View, size: CGSize? = nil, textSize: CGFloat = 13) {
        Self.turnOnAccessibility()
        let hosting = NSHostingView(rootView: AnyView(view.interfaceTextSize(textSize)))
        hosting.frame = NSRect(origin: .zero, size: size ?? hosting.fittingSize)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        host = hosting
        self.window = window
    }

    /// Reads the tree of a view that a window of the test's own holds.
    init(root: NSView) {
        Self.turnOnAccessibility()
        host = root
        window = nil
    }

    private static func turnOnAccessibility() {
        let app = NSApplication.shared
        app.setValue(true, forKey: "accessibilityEnhancedUserInterface")
        app.setValue(true, forKey: "accessibilityEnabled")
    }

    /// Lets SwiftUI's own tasks and layout run, then waits until `reached` holds.
    func settle(
        until reached: () -> Bool = { true }, sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        let host = host
        try await TestSupport.settle(
            window.map { [$0] } ?? [],
            until: {
                host.layoutSubtreeIfNeeded()
                return reached()
            }, sourceLocation: sourceLocation)
    }

    func close() { window?.close() }

    /// Every element, in order.
    var nodes: [Node] {
        var found: [NSObject] = []
        func walk(_ element: Any) {
            guard let object = element as? NSObject else { return }
            found.append(object)
            // A scroll bar's own parts are the system's.
            if Node(object: object).role == .scrollBar { return }
            for child in Node(object: object).children { walk(child) }
        }
        walk(host)
        return found.map(Node.init)
    }

    /// The controls VoiceOver would announce with no name.
    var unnamedControls: [Node] { nodes.filter { $0.isControl && $0.name.isEmpty } }

    func controls(named name: String) -> [Node] { nodes.filter { $0.isControl && $0.name == name } }
}
