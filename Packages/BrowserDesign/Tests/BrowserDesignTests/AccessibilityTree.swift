import AppKit
import SwiftUI

@testable import BrowserDesign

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

        /// The text of the element's descendants, which shows what an unnamed control draws.
        var childText: String {
            let children = (object as? NSAccessibilityProtocol)?.accessibilityChildren() ?? []
            return children.compactMap { child in
                guard let object = child as? NSObject else { return nil }
                let node = Node(object: object)
                return [node.name, node.value, node.childText].filter { !$0.isEmpty }.joined(separator: " ")
            }.filter { !$0.isEmpty }.joined(separator: " / ")
        }

        /// Whether VoiceOver offers a press on the element.
        ///
        /// A test never performs the press of a menu: it opens the menu on the run loop's next turn, in a tracking loop
        /// that nothing in the test process closes, and the test run waits in it for good.
        var canPress: Bool {
            object.responds(to: NSSelectorFromString("accessibilityPerformPress"))
        }
    }

    let host: NSHostingView<AnyView>
    let window: NSWindow

    /// Hosts `view` at `size` in a window that is never put on the screen, with accessibility on so the tree is built.
    init(_ view: some View, size: CGSize? = nil, textSize: CGFloat = TextStyle.baseSize) {
        let app = NSApplication.shared
        app.setValue(true, forKey: "accessibilityEnhancedUserInterface")
        app.setValue(true, forKey: "accessibilityEnabled")
        host = NSHostingView(rootView: AnyView(view.interfaceTextSize(textSize)))
        host.frame = NSRect(origin: .zero, size: size ?? host.fittingSize)
        window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
    }

    /// A pause, not a wait: lets SwiftUI's own tasks and layout run for at most eight passes, and goes on at once when
    /// the tree has the same elements in three passes running.
    func settle() async throws {
        var counts: [Int] = []
        for _ in 0..<8 {
            try await Task.sleep(for: .milliseconds(30))
            host.layoutSubtreeIfNeeded()
            counts.append(nodes.count)
            if counts.count >= 3, Set(counts.suffix(3)).count == 1 { return }
        }
    }

    func close() { window.close() }

    /// Every element, in order.
    var nodes: [Node] {
        var found: [NSObject] = []
        func walk(_ element: Any) {
            guard let object = element as? NSObject else { return }
            found.append(object)
            // A scroll bar's own parts are the system's.
            if Node(object: object).role == .scrollBar { return }
            for child in (element as? NSAccessibilityProtocol)?.accessibilityChildren() ?? [] { walk(child) }
        }
        walk(host)
        return found.map(Node.init)
    }

    /// The controls VoiceOver would announce with no name.
    var unnamedControls: [Node] { nodes.filter { $0.isControl && $0.name.isEmpty } }

    func controls(named name: String) -> [Node] { nodes.filter { $0.isControl && $0.name == name } }
}
